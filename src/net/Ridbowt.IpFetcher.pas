unit Ridbowt.IpFetcher;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Ridbowt.Config, Ridbowt.HttpClient;

type
  TNetState = (nsUnknown, nsOk, nsGeoUnavailable, nsServicesDown, nsOffline);

  TIpGeoData = record
    Ip: string;
    CountryCode: string;   // two-letter code, 'XX' when unknown
    City: string;
    Isp: string;
    Asn: string;           // e.g. 'AS15169'
    Source: string;        // 'ipinfo' | 'geojs' | ''
    ErrorMsg: string;      // '' = success
    State: TNetState;
  end;

  TIpFetcher = class
  private
    FConfig: TAppConfig;
    FIpifyHttp: THttpClient;
    FIpInfoHttp: THttpClient;
    FGeoJSHttp: THttpClient;
    FProbeHttp: THttpClient;
    FLastIp: string;
    FLastGeo: TIpGeoData;
    FHasLastGeo: Boolean;
    FCooldownUntilUnix: Int64;
    FGeoFingerprint: string;   // fingerprint of the geodata the saved time belongs to
    FCancelCheck: TCancelCheck;

    function FetchIpFromIpify(out ANoInternet: Boolean): string;
    function Cancelled: Boolean;
    function Pause(AMs: Integer): Boolean;
    procedure SetCancelCheck(AValue: TCancelCheck);
    function FetchGeoFromIpInfo(const AIp: string): TIpGeoData;
    function FetchGeoFromGeoJS(const AIp: string): TIpGeoData;
    function ProbeOk(const AUrl, AExpected: string): Boolean;
    function CheckInternet: TNetState;
    function CooldownActive: Boolean;
    procedure StartCooldown(ARetryAfterSec: Integer);
    procedure RememberGeo(const AGeo: TIpGeoData; AForced: Boolean);
  public
    constructor Create(AConfig: TAppConfig);
    destructor Destroy; override;

    // AForceUpdate = True -> details are re-requested even if IP is unchanged.
    function Fetch(AForceUpdate: Boolean = False): TIpGeoData;

    property LastIp: string read FLastIp;
    property CooldownUntilUnix: Int64 read FCooldownUntilUnix;
    property CancelCheck: TCancelCheck read FCancelCheck write SetCancelCheck;
  end;

implementation

uses
  fpjson, jsonparser, DateUtils, md5, Ridbowt.Logger;

const
  VALUE_UNKNOWN     = 'N/A';
  COUNTRY_UNKNOWN   = 'XX';
  GEOJS_ORG_UNKNOWN = 'Unknown';  // GeoJS documented sentinel for organization
  GEOJS_ASN_UNKNOWN = 64512;      // GeoJS documented sentinel for ASN

  // Per-service HTTP parameters.
  IPIFY_TIMEOUT_MS    = 5000;
  IPINFO_TIMEOUT_MS   = 10000;
  GEOJS_TIMEOUT_MS    = 5000;
  NET_ATTEMPTS        = 3;
  NET_RETRY_PAUSE_MS  = 1000;

  // Internet connectivity probes.
  PROBE_TIMEOUT_MS = 3000;
  MICROSOFT_PROBE_URL = 'http://www.msftconnecttest.com/connecttest.txt';
  MICROSOFT_PROBE_EXPECTED = 'Microsoft Connect Test';
  EXAMPLE_PROBE_URL = 'https://example.com';
  EXAMPLE_PROBE_EXPECTED = 'Example Domain';

{ --- time helper --- }

// True Unix seconds (UTC), independent of local time zone.
function UnixNowSec: Int64;
begin
  Result := DateTimeToUnix(LocalTimeToUniversal(Now));
end;

// Hash of what the user actually sees (IP, country, city, provider).
// Stored instead of the plain values so no address is written to the INI.
function GeoFingerprintOf(const AGeo: TIpGeoData): string;
begin
  Result := MD5Print(MD5String(AGeo.Ip + '|' + AGeo.CountryCode + '|' +
    AGeo.City + '|' + AGeo.Isp));
end;

{ --- JSON helpers --- }

function ParseJsonObject(const AText: string): TJSONObject;
var
  D: TJSONData;
begin
  Result := nil;
  if Trim(AText) = '' then
    Exit;
  try
    D := GetJSON(AText);
    if D is TJSONObject then
      Result := TJSONObject(D)
    else
      D.Free;
  except
    Result := nil;
  end;
end;

function JStr(AObj: TJSONObject; const AKey: string): string;
var
  I: Integer;
  D: TJSONData;
begin
  Result := '';
  if AObj = nil then
    Exit;

  for I := 0 to AObj.Count - 1 do
  begin
    if SameText(Trim(AObj.Names[I]), AKey) then
    begin
      D := AObj.Items[I];
      if (D <> nil) and (D.JSONType <> jtNull) then
        Result := Trim(D.AsString);
      Exit;
    end;
  end;
end;

function EmptyGeo: TIpGeoData;
begin
  Result := Default(TIpGeoData);
  Result.Ip := VALUE_UNKNOWN;
  Result.CountryCode := COUNTRY_UNKNOWN;
  Result.City := VALUE_UNKNOWN;
  Result.Isp := VALUE_UNKNOWN;
  Result.Asn := VALUE_UNKNOWN;
end;

function CancelledGeo: TIpGeoData;
begin
  Result := EmptyGeo;
  Result.State := nsUnknown;
  Result.ErrorMsg := 'cancelled';
end;

function HasCountry(const D: TIpGeoData): Boolean;
begin
  Result := (Trim(D.CountryCode) <> '') and
    (not SameText(Trim(D.CountryCode), COUNTRY_UNKNOWN));
end;

procedure NormalizeGeo(var D: TIpGeoData);
begin
  if D.CountryCode = '' then
    D.CountryCode := COUNTRY_UNKNOWN;
  if D.City = '' then
    D.City := VALUE_UNKNOWN;
  if D.Isp = '' then
    D.Isp := VALUE_UNKNOWN;
  if D.Asn = '' then
    D.Asn := VALUE_UNKNOWN;
end;

// ipinfo puts ASN and provider into one field: 'AS15169 Google LLC'
procedure SplitIpInfoOrg(const AOrg: string; out AAsn: string; out AIsp: string);
var
  S: string;
  P: Integer;
begin
  AAsn := '';
  AIsp := '';
  S := Trim(AOrg);
  if S = '' then
    Exit;

  if UpperCase(Copy(S, 1, 2)) = 'AS' then
  begin
    P := Pos(' ', S);
    if P > 0 then
    begin
      AAsn := Copy(S, 1, P - 1);
      AIsp := Trim(Copy(S, P + 1, Length(S)));
    end
    else
      AAsn := S;
  end
  else
    AIsp := S;
end;

{ TIpFetcher }

constructor TIpFetcher.Create(AConfig: TAppConfig);
begin
  inherited Create;
  FConfig := AConfig;

  // Three separate HTTP clients with per-service timeouts. All share
  // the same retry count and pause (NET_ATTEMPTS / NET_RETRY_PAUSE_MS).
  FIpifyHttp := THttpClient.Create('RidbowtTrayFlag/2.0',
    IPIFY_TIMEOUT_MS, IPIFY_TIMEOUT_MS);
  FIpInfoHttp := THttpClient.Create('RidbowtTrayFlag/2.0',
    IPINFO_TIMEOUT_MS, IPINFO_TIMEOUT_MS);
  FGeoJSHttp := THttpClient.Create('RidbowtTrayFlag/2.0',
    GEOJS_TIMEOUT_MS, GEOJS_TIMEOUT_MS);

  // Dedicated client for internet connectivity probes.
  FProbeHttp := THttpClient.Create('RidbowtTrayFlag/2.0',
    PROBE_TIMEOUT_MS, PROBE_TIMEOUT_MS);
  FProbeHttp.ResolveTimeoutMs := PROBE_TIMEOUT_MS;
  FProbeHttp.FollowRedirects := False;

  FLastIp := '';
  FHasLastGeo := False;

  // Restore a cooldown that was started before the previous shutdown.
  FCooldownUntilUnix := FConfig.IpInfoCooldownUntil;

  // Restore what the saved geodata update time belongs to.
  FGeoFingerprint := FConfig.GetGeoFingerprint;
end;

destructor TIpFetcher.Destroy;
begin
  FIpifyHttp.Free;
  FIpInfoHttp.Free;
  FGeoJSHttp.Free;
  FProbeHttp.Free;
  inherited Destroy;
end;

function TIpFetcher.ProbeOk(const AUrl, AExpected: string): Boolean;
var
  R: THttpResponse;
begin
  Result := False;

  try
    R := FProbeHttp.Get(AUrl);

    Result :=
      (R.ErrorMsg = '') and
      (R.StatusCode = 200) and
      (Pos(AExpected, R.Body) > 0);
  except
    Result := False;
  end;
end;

procedure TIpFetcher.SetCancelCheck(AValue: TCancelCheck);
begin
  FCancelCheck := AValue;
  FIpifyHttp.CancelCheck := AValue;
  FIpInfoHttp.CancelCheck := AValue;
  FGeoJSHttp.CancelCheck := AValue;
end;

function TIpFetcher.Cancelled: Boolean;
begin
  Result := Assigned(FCancelCheck) and FCancelCheck();
end;

// Interruptible pause. False = the fetch was cancelled.
function TIpFetcher.Pause(AMs: Integer): Boolean;
var
  Elapsed: Integer;
begin
  Elapsed := 0;
  while (Elapsed < AMs) and not Cancelled do
  begin
    Sleep(50);
    Inc(Elapsed, 50);
  end;
  Result := not Cancelled;
end;

function TIpFetcher.CheckInternet: TNetState;
begin
  if Cancelled then
    Exit(nsUnknown);

  // First check Microsoft connectivity endpoint.
  if ProbeOk(MICROSOFT_PROBE_URL, MICROSOFT_PROBE_EXPECTED) then
    Exit(nsServicesDown);

  if Cancelled then
    Exit(nsUnknown);

  // Check example.com only if the Microsoft probe failed.
  if ProbeOk(EXAMPLE_PROBE_URL, EXAMPLE_PROBE_EXPECTED) then
    Exit(nsServicesDown);

  Result := nsOffline;
end;

function TIpFetcher.CooldownActive: Boolean;
begin
  Result := (FCooldownUntilUnix > 0) and (UnixNowSec < FCooldownUntilUnix);
end;

procedure TIpFetcher.StartCooldown(ARetryAfterSec: Integer);
var
  Sec: Integer;
begin
  if ARetryAfterSec > 0 then
    Sec := ARetryAfterSec
  else
    Sec := FConfig.IpInfoCooldownSec;

  FCooldownUntilUnix := UnixNowSec + Sec;

  // Persist immediately so a restart cannot bypass the cooldown.
  FConfig.IpInfoCooldownUntil := FCooldownUntilUnix;
  FConfig.SaveNetworkSettings;
end;

procedure TIpFetcher.RememberGeo(const AGeo: TIpGeoData; AForced: Boolean);
var
  Fp: string;
  Changed: Boolean;
begin
  // Every successful geodata response ends up here (ipinfo or GeoJS).
  // Automatic polling: the "geodata updated" time moves only when the data
  // really differs from what the saved time belongs to (first fix, new IP,
  // changed values). A forced update ("Update IP Now") that succeeded always
  // writes a new time, even if nothing changed.
  Fp := GeoFingerprintOf(AGeo);
  Changed := Fp <> FGeoFingerprint;
  // FHasLastGeo is False until the first successful geodata after launch,
  // so the first fetch after start also writes a new time.
  if Changed or AForced or (not FHasLastGeo) then
  begin
    FGeoFingerprint := Fp;
    FConfig.SaveGeoState(UnixNowSec, Fp);
    if Changed then
      LogInfo('[Network] Geodata changed, update time saved')
    else if AForced then
      LogInfo('[Network] Forced update succeeded, update time saved')
    else
      LogInfo('[Network] First geodata after start, update time saved');
  end;

  FLastGeo := AGeo;
  FLastGeo.State := nsOk;
  FLastIp := AGeo.Ip;
  FHasLastGeo := True;
end;

{ --- Stage 1, primary: ipify (IP only) --- }

function TIpFetcher.FetchIpFromIpify(out ANoInternet: Boolean): string;
const
  URL = 'https://api.ipify.org?format=json';
var
  R: THttpResponse;
  Obj: TJSONObject;
begin
  Result := '';
  ANoInternet := False;

  if Cancelled then
    Exit;

  R := FIpifyHttp.Get(URL);

  // Transport error: check connectivity once, before any retries.
  if R.ErrorMsg <> '' then
  begin
    ANoInternet := CheckInternet = nsOffline;
    if ANoInternet then
      Exit;
  end;

  // Remaining attempts. None after 2xx or 429.
  if ((R.ErrorMsg <> '') or (R.StatusCode < 200) or (R.StatusCode >= 300)) and
     (R.StatusCode <> 429) and (NET_ATTEMPTS > 1) then
  begin
    if not Pause(NET_RETRY_PAUSE_MS) then
      Exit;
    R := FIpifyHttp.GetWithRetry(URL, NET_ATTEMPTS - 1, NET_RETRY_PAUSE_MS);
  end;

  if (R.ErrorMsg <> '') or (R.StatusCode <> 200) then
    Exit;

  Obj := ParseJsonObject(R.Body);
  if Obj = nil then
    Exit;
  try
    Result := JStr(Obj, 'ip');
  finally
    Obj.Free;
  end;
end;

{ --- Stage 2, primary: ipinfo (details) --- }

function TIpFetcher.FetchGeoFromIpInfo(const AIp: string): TIpGeoData;
var
  Url: string;
  R: THttpResponse;
  Obj: TJSONObject;
  AsnPart, IspPart: string;
begin
  Result := Default(TIpGeoData);
  Result.Ip := AIp;

  Url := 'https://ipinfo.io/' + AIp + '/json';
  if FConfig.IpInfoToken <> '' then
    Url := Url + '?token=' + FConfig.IpInfoToken;

  if FConfig.IpInfoToken <> '' then
  LogInfo('[Network] IPinfo request uses API token')
else
  LogInfo('[Network] IPinfo request without API token');

R := FIpInfoHttp.GetWithRetry(Url, NET_ATTEMPTS, NET_RETRY_PAUSE_MS);

  // HTTP 429 -> start cooldown, caller must fall back to GeoJS
  if R.StatusCode = 429 then
  begin
    StartCooldown(R.RetryAfterSec);
    Result.ErrorMsg := 'ipinfo: HTTP 429, cooldown started';
    Exit;
  end;

  if R.ErrorMsg <> '' then
  begin
    Result.ErrorMsg := 'ipinfo: ' + R.ErrorMsg;
    Exit;
  end;

  if R.StatusCode <> 200 then
  begin
    Result.ErrorMsg := 'ipinfo: HTTP ' + IntToStr(R.StatusCode);
    Exit;
  end;

  Obj := ParseJsonObject(R.Body);
  if Obj = nil then
  begin
    Result.ErrorMsg := 'ipinfo: invalid JSON';
    Exit;
  end;

  try
    Result.Ip := JStr(Obj, 'ip');
    if Result.Ip = '' then
      Result.Ip := AIp;

    Result.CountryCode := UpperCase(JStr(Obj, 'country'));
    Result.City := JStr(Obj, 'city');

    SplitIpInfoOrg(JStr(Obj, 'org'), AsnPart, IspPart);
    Result.Asn := AsnPart;
    Result.Isp := IspPart;

    Result.Source := 'ipinfo';

    if not HasCountry(Result) then
      Result.ErrorMsg := 'ipinfo: country code unavailable';
  finally
    Obj.Free;
  end;
end;

{ --- GeoJS: fallback for both stages. AIp = '' -> current IP endpoint --- }

function TIpFetcher.FetchGeoFromGeoJS(const AIp: string): TIpGeoData;
var
  Url: string;
  R: THttpResponse;
  Obj: TJSONObject;
  OrgName, AsnStr: string;
  AsnNum: Integer;
  OrgIsUnknown: Boolean;
begin
  Result := Default(TIpGeoData);

  if AIp = '' then
    Url := 'https://get.geojs.io/v1/ip/geo.json'
  else
    Url := 'https://get.geojs.io/v1/ip/geo/' + AIp + '.json';

  R := FGeoJSHttp.GetWithRetry(Url, NET_ATTEMPTS, NET_RETRY_PAUSE_MS);

  if R.ErrorMsg <> '' then
  begin
    Result.ErrorMsg := 'GeoJS: ' + R.ErrorMsg;
    Exit;
  end;

  if R.StatusCode <> 200 then
  begin
    Result.ErrorMsg := 'GeoJS: HTTP ' + IntToStr(R.StatusCode);
    Exit;
  end;

  Obj := ParseJsonObject(R.Body);
  if Obj = nil then
  begin
    Result.ErrorMsg := 'GeoJS: invalid JSON';
    Exit;
  end;

  try
    Result.Ip := JStr(Obj, 'ip');
    Result.CountryCode := UpperCase(JStr(Obj, 'country_code'));
    Result.City := JStr(Obj, 'city');

    OrgName := JStr(Obj, 'organization_name');
    OrgIsUnknown := (OrgName = '') or SameText(OrgName, GEOJS_ORG_UNKNOWN);
    if not OrgIsUnknown then
      Result.Isp := OrgName;

    // 64512 lies inside the RFC 6996 private-use ASN range, so it is NOT a
    // universal "missing" marker. It is dropped only when GeoJS also reports
    // the organization as unknown, i.e. the documented sentinel case.
    AsnStr := JStr(Obj, 'asn');
    AsnNum := StrToIntDef(AsnStr, 0);
    if AsnNum > 0 then
    begin
      if (AsnNum <> GEOJS_ASN_UNKNOWN) or (not OrgIsUnknown) then
        Result.Asn := 'AS' + IntToStr(AsnNum);
    end;

    Result.Source := 'geojs';

    if Result.Ip = '' then
      Result.ErrorMsg := 'GeoJS: no IP in response';
  finally
    Obj.Free;
  end;
end;

{ --- Pipeline --- }

function TIpFetcher.Fetch(AForceUpdate: Boolean): TIpGeoData;
var
  CurrentIp, IpSource, Errors: string;
  Details: TIpGeoData;
  IpFromIpify: Boolean;
  NoInternet: Boolean;

  procedure AddErr(const S: string);
  begin
    if S = '' then
      Exit;
    if Errors <> '' then
      Errors := Errors + '; ';
    Errors := Errors + S;
  end;

begin
  Errors := '';
  CurrentIp := '';
  IpSource := '';
  IpFromIpify := False;
  Details := Default(TIpGeoData);

  // === Step 1: obtain IP. ipify first, GeoJS as fallback. ===
  LogInfo('[Network] IP request: ipify');
  CurrentIp := FetchIpFromIpify(NoInternet);

  if Cancelled then
    Exit(CancelledGeo);

  if CurrentIp <> '' then
  begin
    IpFromIpify := True;
    IpSource := 'ipify';
    LogInfo('[Network] IP obtained from ipify: ' + CurrentIp);
  end
  else if NoInternet then
    AddErr('ipify unavailable')
  else
  begin
    AddErr('ipify unavailable');
    LogWarn('[Network] ipify unavailable, switching to GeoJS');

    LogInfo('[Network] IP request: GeoJS (fallback: ipify unavailable)');
    Details := FetchGeoFromGeoJS('');

    if (Details.ErrorMsg = '') and (Details.Ip <> '') then
    begin
      CurrentIp := Details.Ip;
      IpSource := 'geojs';
      LogInfo('[Network] IP obtained from GeoJS: ' + CurrentIp);
    end
    else
    begin
      AddErr('GeoJS IP fallback: ' + Details.ErrorMsg);
      LogWarn('[Network] GeoJS IP fallback failed: ' + Details.ErrorMsg);
    end;
  end;

  if Cancelled then
    Exit(CancelledGeo);

  // No IP from any source.
  if CurrentIp = '' then
  begin
    LogWarn('[Network] All IP sources failed');

    FHasLastGeo := False;

    Result := EmptyGeo;
    // Connectivity was already checked (or ipify answered), no second probe.
    if NoInternet then
      Result.State := nsOffline
    else
      Result.State := nsServicesDown;
    Result.ErrorMsg := Errors;

    if Result.State = nsServicesDown then
      LogWarn('[Network] Internet is available, but IP services are down')
    else
      LogWarn('[Network] Internet connectivity could not be confirmed');

    Exit;
  end;

  // === Step 2: decide whether details need to be (re)fetched. ===
  if (not AForceUpdate) and (CurrentIp = FLastIp) and FHasLastGeo then
  begin
    LogInfo('[Network] Geo request: none (IP unchanged, cached details from ' +
      FLastGeo.Source + ')');
    Result := FLastGeo;
    Exit;
  end;

  // === Step 3: obtain geodata. ===
  // ipinfo is allowed ONLY when IP came from ipify and cooldown is not active.
  if IpFromIpify and (not CooldownActive) then
  begin
    if AForceUpdate then
      LogInfo('[Network] Geo request: ipinfo (forced update)')
    else if not FHasLastGeo then
      LogInfo('[Network] Geo request: ipinfo (first fix)')
    else
      LogInfo('[Network] Geo request: ipinfo (IP changed)');

    Details := FetchGeoFromIpInfo(CurrentIp);

    if Details.ErrorMsg = '' then
    begin
      // Clear cooldown on successful ipinfo response.
      if FCooldownUntilUnix > 0 then
      begin
        FCooldownUntilUnix := 0;
        FConfig.IpInfoCooldownUntil := 0;
        FConfig.SaveNetworkSettings;
      end;

      NormalizeGeo(Details);
      Details.Ip := CurrentIp;
      Details.Source := 'ipinfo';
      Details.State := nsOk;
      RememberGeo(Details, AForceUpdate);

      LogInfo('[Network] Geodata obtained from ipinfo');
      Result := Details;
      Exit;
    end;

    // A cancelled request must not start a cooldown.
    if Cancelled then
      Exit(CancelledGeo);

    // Start cooldown after ipinfo failure.
    if not CooldownActive then
      StartCooldown(-1);

    AddErr('ipinfo failed: ' + Details.ErrorMsg);
    LogWarn('[Network] ipinfo failed: ' + Details.ErrorMsg);
  end
  else if IpFromIpify and CooldownActive then
  begin
    AddErr('ipinfo skipped: cooldown active');

    LogInfo('[Network] Geo request: ipinfo skipped (cooldown active, ' +
      IntToStr(FCooldownUntilUnix - UnixNowSec) + ' s left)');
  end;

  // === Step 4: GeoJS geodata fallback. ===
  // If IP came from GeoJS, reuse its response when available.
  if (IpSource = 'geojs') and
     (Details.Ip = CurrentIp) and
     (Details.ErrorMsg = '') then
  begin
    LogInfo('[Network] Geo request: none (reusing GeoJS payload from IP fallback)');

    NormalizeGeo(Details);
    Details.Ip := CurrentIp;
    Details.Source := 'geojs';

    if not HasCountry(Details) then
    begin
      FHasLastGeo := False;

      Details.State := nsGeoUnavailable;
      Details.ErrorMsg := 'GeoJS: country code unavailable';
      LogWarn('[Network] IP obtained, but GeoJS country is unavailable');
      Result := Details;
      Exit;
    end;

    Details.State := nsOk;
    RememberGeo(Details, AForceUpdate);

    Result := Details;
    Exit;
  end;

  if Cancelled then
    Exit(CancelledGeo);

  LogInfo('[Network] Geo request: GeoJS (fallback for geodata)');
  Details := FetchGeoFromGeoJS(CurrentIp);

  if Details.ErrorMsg = '' then
  begin
    NormalizeGeo(Details);
    Details.Ip := CurrentIp;
    Details.Source := 'geojs';

    if not HasCountry(Details) then
    begin
      FHasLastGeo := False;

      Details.State := nsGeoUnavailable;
      Details.ErrorMsg := 'GeoJS: country code unavailable';
      LogWarn('[Network] IP obtained, but GeoJS country is unavailable');
      Result := Details;
      Exit;
    end;

    Details.State := nsOk;
    RememberGeo(Details, AForceUpdate);

    LogInfo('[Network] Geodata obtained from GeoJS');
    Result := Details;
    Exit;
  end;

  AddErr('GeoJS geo failed: ' + Details.ErrorMsg);
  LogWarn('[Network] GeoJS geodata failed: ' + Details.ErrorMsg);

  // Both geodata sources failed for a known IP.
  // Do NOT mix old geodata with the new IP.
  LogWarn('[Network] Geodata unavailable for IP: ' + CurrentIp);

  FHasLastGeo := False;

  Result := EmptyGeo;
  Result.Ip := CurrentIp;
  Result.State := nsGeoUnavailable;
  Result.ErrorMsg := Errors;
end;

end.