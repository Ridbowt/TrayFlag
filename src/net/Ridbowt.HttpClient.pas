unit Ridbowt.HttpClient;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  // Transport-level result. HTTP error statuses (429, 404, ...) are NOT
  // transport errors: StatusCode is returned as-is for the caller to decide.
  THttpResponse = record
    StatusCode: Integer;     // 0 = request never reached the server
    Body: string;            // raw response bytes (UTF-8 for JSON APIs)
    RetryAfterSec: Integer;  // -1 = header absent or not a number of seconds
    ErrorMsg: string;        // '' = transport OK
  end;

  // Returns True when the current operation must be abandoned.
  TCancelCheck = function: Boolean of object;

  THttpClient = class
  private
    FUserAgent: string;
    FResolveTimeoutMs: Integer;
    FConnectTimeoutMs: Integer;
    FSendTimeoutMs: Integer;
    FReceiveTimeoutMs: Integer;
    FFollowRedirects: Boolean;
    FCancelCheck: TCancelCheck;
    FBlockedUntilTick: QWord;   // set by HTTP 429 with Retry-After
    function DoGet(const AUrl: string): THttpResponse;
    function Cancelled: Boolean;
  public
    constructor Create(const AUserAgent: string = 'RidbowtTrayFlag/2.0';
      AConnectTimeoutMs: Integer = 8000; AReceiveTimeoutMs: Integer = 10000);

    // HTTPS GET via WinHTTP. Never raises.
    function Get(const AUrl: string): THttpResponse;

    // Retries up to AAttempts times with ARetryPauseMs between attempts.
    // A successful HTTP 2xx response short-circuits the loop; HTTP 4xx/5xx and
    // transport errors count as failures. Returned Body/StatusCode/ErrorMsg
    // belong to the last attempt performed.
    function GetWithRetry(const AUrl: string; AAttempts: Integer;
      ARetryPauseMs: Integer): THttpResponse;

    property UserAgent: string read FUserAgent write FUserAgent;
    property ResolveTimeoutMs: Integer read FResolveTimeoutMs write FResolveTimeoutMs;
    property FollowRedirects: Boolean read FFollowRedirects write FFollowRedirects;
    property CancelCheck: TCancelCheck read FCancelCheck write FCancelCheck;
  end;

implementation

uses
  Windows, Ridbowt.Logger;

type
  HWinHttp = Pointer;
  PWinDWord = ^DWORD;

const
  WINHTTP_ACCESS_TYPE_DEFAULT_PROXY   = 0;   // Windows 7 fallback
  WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY = 4;   // Windows 8.1+
  WINHTTP_OPTION_SECURE_PROTOCOLS     = 84;
  WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2 = $00000800;
  WINHTTP_FLAG_SECURE                 = $00800000;
  WINHTTP_QUERY_STATUS_CODE           = 19;
  WINHTTP_QUERY_CUSTOM                = 65535;
  WINHTTP_QUERY_FLAG_NUMBER           = $20000000;
  WINHTTP_OPTION_REDIRECT_POLICY      = 88;
  WINHTTP_OPTION_REDIRECT_POLICY_NEVER = 0;

function WinHttpOpen(pwszUserAgent: PWideChar; dwAccessType: DWORD;
  pwszProxyName: PWideChar; pwszProxyBypass: PWideChar; dwFlags: DWORD): HWinHttp;
  stdcall; external 'winhttp.dll' name 'WinHttpOpen';

function WinHttpSetTimeouts(hInternet: HWinHttp; nResolveTimeout: Integer;
  nConnectTimeout: Integer; nSendTimeout: Integer; nReceiveTimeout: Integer): LongBool;
  stdcall; external 'winhttp.dll' name 'WinHttpSetTimeouts';

function WinHttpSetOption(hInternet: HWinHttp; dwOption: DWORD;
  lpBuffer: Pointer; dwBufferLength: DWORD): LongBool;
  stdcall; external 'winhttp.dll' name 'WinHttpSetOption';

function WinHttpConnect(hSession: HWinHttp; pswzServerName: PWideChar;
  nServerPort: Word; dwReserved: DWORD): HWinHttp;
  stdcall; external 'winhttp.dll' name 'WinHttpConnect';

function WinHttpOpenRequest(hConnect: HWinHttp; pwszVerb: PWideChar;
  pwszObjectName: PWideChar; pwszVersion: PWideChar; pwszReferrer: PWideChar;
  ppwszAcceptTypes: Pointer; dwFlags: DWORD): HWinHttp;
  stdcall; external 'winhttp.dll' name 'WinHttpOpenRequest';

function WinHttpSendRequest(hRequest: HWinHttp; lpszHeaders: PWideChar;
  dwHeadersLength: DWORD; lpOptional: Pointer; dwOptionalLength: DWORD;
  dwTotalLength: DWORD; dwContext: PtrUInt): LongBool;
  stdcall; external 'winhttp.dll' name 'WinHttpSendRequest';

function WinHttpReceiveResponse(hRequest: HWinHttp; lpReserved: Pointer): LongBool;
  stdcall; external 'winhttp.dll' name 'WinHttpReceiveResponse';

function WinHttpQueryHeaders(hRequest: HWinHttp; dwInfoLevel: DWORD;
  pwszName: PWideChar; lpBuffer: Pointer; lpdwBufferLength: PWinDWord;
  lpdwIndex: PWinDWord): LongBool;
  stdcall; external 'winhttp.dll' name 'WinHttpQueryHeaders';

function WinHttpQueryDataAvailable(hRequest: HWinHttp;
  lpdwNumberOfBytesAvailable: PWinDWord): LongBool;
  stdcall; external 'winhttp.dll' name 'WinHttpQueryDataAvailable';

function WinHttpReadData(hRequest: HWinHttp; lpBuffer: Pointer;
  dwNumberOfBytesToRead: DWORD; lpdwNumberOfBytesRead: PWinDWord): LongBool;
  stdcall; external 'winhttp.dll' name 'WinHttpReadData';

function WinHttpCloseHandle(hInternet: HWinHttp): LongBool;
  stdcall; external 'winhttp.dll' name 'WinHttpCloseHandle';

{ --- helpers --- }

procedure SplitUrl(const AUrl: string; out AHost: string; out APort: Word;
  out APath: string; out ASecure: Boolean);
var
  S, HostPart: string;
  P, PortNum: Integer;
begin
  AHost := '';
  APath := '/';
  ASecure := True;
  APort := 443;

  S := AUrl;
  if Pos('https://', LowerCase(S)) = 1 then
  begin
    ASecure := True;
    Delete(S, 1, 8);
  end
  else if Pos('http://', LowerCase(S)) = 1 then
  begin
    ASecure := False;
    Delete(S, 1, 7);
  end;

  P := Pos('/', S);
  if P > 0 then
  begin
    HostPart := Copy(S, 1, P - 1);
    APath := Copy(S, P, Length(S));
  end
  else
  begin
    // No path separator: the remainder may still carry a query string,
    // e.g. 'api.ipify.org?format=json'. The host must not include it,
    // and the query must be preserved in the request path.
    P := Pos('?', S);
    if P > 0 then
    begin
      HostPart := Copy(S, 1, P - 1);
      APath := '/' + Copy(S, P, Length(S));
    end
    else
      HostPart := S;
  end;

  P := Pos(':', HostPart);
  if P > 0 then
  begin
    AHost := Copy(HostPart, 1, P - 1);
    PortNum := StrToIntDef(Copy(HostPart, P + 1, Length(HostPart)), 0);
    if (PortNum > 0) and (PortNum <= 65535) then
      APort := Word(PortNum)
    else if ASecure then
      APort := 443
    else
      APort := 80;
  end
  else
  begin
    AHost := HostPart;
    if ASecure then
      APort := 443
    else
      APort := 80;
  end;
end;

{ THttpClient }

constructor THttpClient.Create(const AUserAgent: string;
  AConnectTimeoutMs: Integer; AReceiveTimeoutMs: Integer);
begin
  inherited Create;
  FUserAgent := AUserAgent;
  FResolveTimeoutMs := 5000;
  FConnectTimeoutMs := AConnectTimeoutMs;
  FSendTimeoutMs := AConnectTimeoutMs;
  FReceiveTimeoutMs := AReceiveTimeoutMs;
  FFollowRedirects := True;
end;

// Service name is derived from the host, so every request is labelled
// regardless of which code path (primary, fallback, retry) issued it.
function ServiceNameByHost(const AHost: string): string;
var
  H: string;
begin
  H := LowerCase(AHost);
  if Pos('ipify', H) > 0 then
    Result := 'ipify'
  else if Pos('ipinfo', H) > 0 then
    Result := 'ipinfo'
  else if Pos('geojs', H) > 0 then
    Result := 'GeoJS'
  else
    Result := AHost;
end;

function THttpClient.Get(const AUrl: string): THttpResponse;
var
  Host, Path: string;
  Port: Word;
  Secure: Boolean;
  Svc: string;
  NowTick: QWord;
begin
  SplitUrl(AUrl, Host, Port, Path, Secure);
  if Host = '' then
    Svc := 'invalid-url'
  else
    Svc := ServiceNameByHost(Host);

  NowTick := SysUtils.GetTickCount64;
  if NowTick < FBlockedUntilTick then
  begin
    Result := Default(THttpResponse);
    Result.StatusCode := 429;
    Result.RetryAfterSec := (FBlockedUntilTick - NowTick + 999) div 1000;
    LogInfo('[Network] ' + Svc + ': request skipped, Retry-After ' +
      IntToStr(Result.RetryAfterSec) + ' s left');
    Exit;
  end;

  LogInfo('[Network] Request -> ' + Svc + ' (' + Host + ')');

  Result := DoGet(AUrl);

  if (Result.StatusCode = 429) and (Result.RetryAfterSec > 0) then
    FBlockedUntilTick := SysUtils.GetTickCount64 +
      QWord(Result.RetryAfterSec) * 1000;

  if Result.ErrorMsg <> '' then
    LogWarn('[Network] ' + Svc + ': transport error - ' + Result.ErrorMsg)
  else if Result.StatusCode = 429 then
    LogWarn('[Network] ' + Svc + ': HTTP 429 (rate limited), Retry-After=' +
      IntToStr(Result.RetryAfterSec))
  else if (Result.StatusCode >= 200) and (Result.StatusCode < 300) then
    LogInfo('[Network] ' + Svc + ': HTTP ' + IntToStr(Result.StatusCode) +
      ', ' + IntToStr(Length(Result.Body)) + ' bytes')
  else
    LogWarn('[Network] ' + Svc + ': HTTP ' + IntToStr(Result.StatusCode));
end;

function THttpClient.DoGet(const AUrl: string): THttpResponse;
var
  Host, Path: string;
  Port: Word;
  Secure: Boolean;
  hSession, hConnect, hRequest: HWinHttp;
  WAgent, WHost, WVerb, WPath, WHeader: WideString;
  ReqFlags: DWORD;
  RedirPolicy: DWORD;
  Status, Len, Idx: DWORD;
  RetryBuf: array[0..127] of WideChar;
  RetryLen: DWORD;
  RetryStr: string;
  Buf: array[0..8191] of Byte;
  Available, ToRead, Got: DWORD;
  Acc: TMemoryStream;
  Done: Boolean;
begin
  Result.StatusCode := 0;
  Result.Body := '';
  Result.RetryAfterSec := -1;
  Result.ErrorMsg := '';

  SplitUrl(AUrl, Host, Port, Path, Secure);
  if Host = '' then
  begin
    Result.ErrorMsg := 'Invalid URL';
    Exit;
  end;

  WAgent := WideString(FUserAgent);
  hSession := WinHttpOpen(PWideChar(WAgent),
    WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, nil, nil, 0);
  if hSession = nil then
  begin
    // Windows 7/8: no automatic proxy, TLS 1.2 is off by default.
    hSession := WinHttpOpen(PWideChar(WAgent),
      WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, nil, nil, 0);
    if hSession <> nil then
    begin
      ReqFlags := WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2;
      WinHttpSetOption(hSession, WINHTTP_OPTION_SECURE_PROTOCOLS,
        @ReqFlags, SizeOf(ReqFlags));
    end;
  end;
  if hSession = nil then
  begin
    Result.ErrorMsg := 'WinHttpOpen failed, code ' + IntToStr(Integer(GetLastError));
    Exit;
  end;

  try
    WinHttpSetTimeouts(hSession, FResolveTimeoutMs, FConnectTimeoutMs,
      FSendTimeoutMs, FReceiveTimeoutMs);

    WHost := WideString(Host);
    hConnect := WinHttpConnect(hSession, PWideChar(WHost), Port, 0);
    if hConnect = nil then
    begin
      Result.ErrorMsg := 'WinHttpConnect failed, code ' + IntToStr(Integer(GetLastError));
      Exit;
    end;

    try
      WVerb := WideString('GET');
      WPath := WideString(Path);

      ReqFlags := 0;
      if Secure then
        ReqFlags := WINHTTP_FLAG_SECURE;

      hRequest := WinHttpOpenRequest(hConnect, PWideChar(WVerb),
        PWideChar(WPath), nil, nil, nil, ReqFlags);
      if hRequest = nil then
      begin
        Result.ErrorMsg := 'WinHttpOpenRequest failed, code ' + IntToStr(Integer(GetLastError));
        Exit;
      end;

      try
        if not FFollowRedirects then
        begin
          RedirPolicy := WINHTTP_OPTION_REDIRECT_POLICY_NEVER;

          if not WinHttpSetOption(hRequest,
            WINHTTP_OPTION_REDIRECT_POLICY,
            @RedirPolicy, SizeOf(RedirPolicy)) then
          begin
            Result.ErrorMsg := 'Failed to disable HTTP redirects, code ' +
              IntToStr(Integer(GetLastError));
            Exit;
          end;
        end;

        if not WinHttpSendRequest(hRequest, nil, 0, nil, 0, 0, 0) then
        begin
          Result.ErrorMsg := 'WinHttpSendRequest failed, code ' + IntToStr(Integer(GetLastError));
          Exit;
        end;

        if not WinHttpReceiveResponse(hRequest, nil) then
        begin
          Result.ErrorMsg := 'WinHttpReceiveResponse failed, code ' + IntToStr(Integer(GetLastError));
          Exit;
        end;

        // --- HTTP status code ---
        Status := 0;
        Len := SizeOf(Status);
        Idx := 0;
        if WinHttpQueryHeaders(hRequest,
          WINHTTP_QUERY_STATUS_CODE or WINHTTP_QUERY_FLAG_NUMBER,
          nil, @Status, @Len, @Idx) then
          Result.StatusCode := Integer(Status);

        // --- Retry-After (needed for ipinfo cooldown) ---
        FillChar(RetryBuf, SizeOf(RetryBuf), 0);
        RetryLen := SizeOf(RetryBuf);
        Idx := 0;
        WHeader := WideString('Retry-After');
        if WinHttpQueryHeaders(hRequest, WINHTTP_QUERY_CUSTOM,
          PWideChar(WHeader), @RetryBuf[0], @RetryLen, @Idx) then
        begin
          RetryStr := Trim(string(PWideChar(@RetryBuf[0])));
          if RetryStr <> '' then
            Result.RetryAfterSec := StrToIntDef(RetryStr, -1);
        end;

        // --- Body ---
        Acc := TMemoryStream.Create;
        try
          Done := False;
          while not Done do
          begin
            Available := 0;
            if not WinHttpQueryDataAvailable(hRequest, @Available) then
              Done := True
            else if Available = 0 then
              Done := True
            else
            begin
              ToRead := Available;
              if ToRead > SizeOf(Buf) then
                ToRead := SizeOf(Buf);
              Got := 0;
              if not WinHttpReadData(hRequest, @Buf[0], ToRead, @Got) then
                Done := True
              else if Got = 0 then
                Done := True
              else
                Acc.WriteBuffer(Buf[0], Got);
            end;
          end;

          if Acc.Size > 0 then
          begin
            SetLength(Result.Body, Acc.Size);
            Move(Acc.Memory^, Result.Body[1], Acc.Size);
          end;
        finally
          Acc.Free;
        end;
      finally
        WinHttpCloseHandle(hRequest);
      end;
    finally
      WinHttpCloseHandle(hConnect);
    end;
  finally
    WinHttpCloseHandle(hSession);
  end;
end;

function THttpClient.Cancelled: Boolean;
begin
  Result := Assigned(FCancelCheck) and FCancelCheck();
end;

function THttpClient.GetWithRetry(const AUrl: string; AAttempts: Integer;
  ARetryPauseMs: Integer): THttpResponse;
var
  I, Elapsed: Integer;
begin
  Result := Default(THttpResponse);
  Result.RetryAfterSec := -1;
  Result.ErrorMsg := 'cancelled';

  if AAttempts < 1 then
    AAttempts := 1;

  for I := 1 to AAttempts do
  begin
    if Cancelled then
      Exit;

    Result := Get(AUrl);

    // 2xx: done. 429: the server asked us to stop.
    if (Result.StatusCode = 429) or
       ((Result.ErrorMsg = '') and
        (Result.StatusCode >= 200) and (Result.StatusCode < 300)) then
      Exit;

    if I < AAttempts then
    begin
      Elapsed := 0;
      while (Elapsed < ARetryPauseMs) and not Cancelled do
      begin
        Sleep(50);
        Inc(Elapsed, 50);
      end;
    end;
  end;
end;

end.