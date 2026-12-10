unit Ridbowt.GitHubReleaseChecker;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs;

type
  TGitHubReleaseChecker = class(TThread)
  private
    FLock: TCriticalSection;
    FLatestVersion: string;
    FReleaseNotes: string;
    FMessage: string;
    FErrorMessage: string;
    FCompleted: Boolean;
    procedure StoreResult(
      const AVersion, AReleaseNotes, AMessage, AError: string);
  protected
    procedure Execute; override;
  public
    constructor Create;
    destructor Destroy; override;

    // Main thread: returns True when the check has completed.
    function TakeResult(
      out AVersion, AReleaseNotes, AMessage, AError: string): Boolean;
  end;

implementation

uses
  Ridbowt.HttpClient,
  Ridbowt.Logger,
  Ridbowt.Constants;

{ TGitHubReleaseChecker }

constructor TGitHubReleaseChecker.Create;
begin
  inherited Create(True);
  FreeOnTerminate := False;

  FLock := TCriticalSection.Create;
  FLatestVersion := '';
  FReleaseNotes := '';
  FMessage := '';
  FErrorMessage := '';
  FCompleted := False;

  Start;
end;

destructor TGitHubReleaseChecker.Destroy;
begin
  Terminate;
  WaitFor;
  FLock.Free;
  inherited Destroy;
end;

procedure TGitHubReleaseChecker.StoreResult(
  const AVersion, AReleaseNotes, AMessage, AError: string);
begin
  FLock.Acquire;
  try
    FLatestVersion := AVersion;
    FReleaseNotes := AReleaseNotes;
    FMessage := AMessage;
    FErrorMessage := AError;
    FCompleted := True;
  finally
    FLock.Release;
  end;
end;

function TGitHubReleaseChecker.TakeResult(
  out AVersion, AReleaseNotes, AMessage, AError: string): Boolean;
begin
  AVersion := '';
  AReleaseNotes := '';
  AMessage := '';
  AError := '';

  FLock.Acquire;
  try
    Result := FCompleted;

    if Result then
    begin
      AVersion := FLatestVersion;
      AReleaseNotes := FReleaseNotes;
      AMessage := FMessage;
      AError := FErrorMessage;
      FCompleted := False;
    end;
  finally
    FLock.Release;
  end;
end;

procedure TGitHubReleaseChecker.Execute;
var
  Http: THttpClient;
  Response: THttpResponse;
  Lines: TStringList;
  I, SeparatorPos: Integer;
  Line, Key, Value: string;
  Version, ReleaseNotes, MessageText, ErrorText: string;
begin
  Version := '';
  ReleaseNotes := '';
  MessageText := '';
  ErrorText := '';

  Http := nil;
  Lines := nil;

  try
    try
      LogInfo('[Updates] Checking for updates');

      Http := THttpClient.Create(
        'RidbowtTrayFlag/' + APP_VERSION,
        5000,
        5000
      );

      Response := Http.Get(URL_MANIFEST);

      if Response.StatusCode <> 200 then
      begin
        if Response.ErrorMsg <> '' then
          ErrorText := Response.ErrorMsg
        else
          ErrorText := 'HTTP status: ' +
            IntToStr(Response.StatusCode);
      end
      else
      begin
        Lines := TStringList.Create;
        Lines.Text := Response.Body;

        for I := 0 to Lines.Count - 1 do
        begin
          Line := Trim(Lines[I]);

          if Line = '' then
            Continue;

          SeparatorPos := Pos(':', Line);

          if SeparatorPos = 0 then
            Continue;

          Key := UpperCase(Trim(Copy(Line, 1, SeparatorPos - 1)));
          Value := Trim(Copy(Line, SeparatorPos + 1, MaxInt));

          if Key = 'VER' then
            Version := Value
          else if Key = 'REL' then
            ReleaseNotes := Value
          else if Key = 'MES' then
            MessageText := Value;
        end;

        if Version = '' then
          raise Exception.Create('Version field VER is missing');

        // Remove optional "v" prefix.
        if (Length(Version) > 0) and
           (LowerCase(Version[1]) = 'v') then
          Delete(Version, 1, 1);

        if Version = '' then
          raise Exception.Create('Version field VER is empty');
      end;

    except
      on E: Exception do
        ErrorText := E.Message;
    end;

  finally
    Lines.Free;
    Http.Free;
  end;

  if ErrorText <> '' then
  begin
    LogInfo('[Updates] Check failed: ' + ErrorText);
    StoreResult('', '', '', ErrorText);
  end
  else
  begin
    LogInfo('[Updates] Latest version: ' + Version);
    StoreResult(Version, ReleaseNotes, MessageText, '');
  end;
end;

end.