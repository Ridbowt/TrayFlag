unit Ridbowt.Config;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, IniFiles, syncobjs, Forms;

type
  TAppConfig = class
  private
    FIniFile: TIniFile;
    FIniPath: string;
    FLock: TCriticalSection;
    FPortableMode: Boolean;
    FGeoUpdatedUnix: Int64;     // when the shown geodata was obtained/changed, Unix UTC; 0 = never
    FGeoFingerprint: string;    // hash of the geodata that time belongs to
    procedure CreateDefaultIni;
    procedure CheckAndUpdateVersion;
    procedure MigrateLegacyIpInfoToken;
  public
    // Settings
    Language: string;
    VolumeLevel: string;       // '0' (off), 'low', 'medium', 'high'
    ShortcutPrompted: Boolean;
    Autostart: Boolean;
    Notifications: Boolean;
    Sound: Boolean;
    UpdateInterval: Integer;   // seconds, 0 = off, 5-600, default 15
    IdleThresholdMins: Integer; // 0 = disabled
    IdleIntervalMins: Integer;
    LogEnabled: Boolean;

    // [Network] settings
    IpInfoToken: string;         // optional API token, empty = ipinfo without token
    IpInfoCooldownSec: Integer;  // cooldown duration after HTTP 429, seconds
    IpInfoCooldownUntil: Int64;  // cooldown deadline, Unix seconds (UTC); 0 = none

    constructor Create;
    destructor Destroy; override;
    procedure LoadSettings;
    procedure SaveSettings;
    procedure SaveNetworkSettings;
    function SetPortableMode(AEnabled: Boolean;
      out AUserDeclined: Boolean;
      const ADialogTitle, ADialogMessage, AYesText, ANoText,
      ACancelText: string): Boolean;
    // Geodata update time (thread-safe: written by the worker, read by the UI).
    function GetGeoUpdatedUnix: Int64;
    function GetGeoFingerprint: string;
    procedure SaveGeoState(AUnix: Int64; const AFingerprint: string);
    property IniPath: string read FIniPath;
    property PortableMode: Boolean read FPortableMode;
  end;

implementation

uses
  Controls, Dialogs, StdCtrls, LCLIntf,
  Ridbowt.Constants, Ridbowt.Paths, Ridbowt.Logger;

const
  // Single source of truth for the ipinfo cooldown default (120 seconds).
  DEFAULT_IPINFO_COOLDOWN_SEC = 120;

function CopyFileVerified(const ASource, ADestination: string): Boolean;
var
  SourceStream, DestStream: TFileStream;
  SourceBuffer, DestBuffer: array[0..8191] of Byte;
  BytesRead: Integer;
  TempFile: string;
  BackupFile: string;
begin
  Result := False;

  if not FileExists(ASource) then
    Exit;

  TempFile := ADestination + '.tmp';
  BackupFile := ADestination + '.replace';

  if FileExists(TempFile) or FileExists(BackupFile) then
    Exit;

  SourceStream := nil;
  DestStream := nil;

  try
    try
      if not ForceDirectories(ExtractFileDir(ADestination)) then
        Exit;

      // Copy the source into a temporary file.
      SourceStream := TFileStream.Create(
        ASource, fmOpenRead or fmShareDenyWrite);
      DestStream := TFileStream.Create(TempFile, fmCreate);
      DestStream.CopyFrom(SourceStream, 0);

      FreeAndNil(DestStream);
      FreeAndNil(SourceStream);

      // Verify the temporary copy.
      SourceStream := TFileStream.Create(
        ASource, fmOpenRead or fmShareDenyWrite);
      DestStream := TFileStream.Create(
        TempFile, fmOpenRead or fmShareDenyWrite);

      if SourceStream.Size <> DestStream.Size then
        Exit;

      while SourceStream.Position < SourceStream.Size do
      begin
        BytesRead := SourceStream.Read(SourceBuffer, SizeOf(SourceBuffer));

        if BytesRead <= 0 then
          Exit;

        if DestStream.Read(DestBuffer, BytesRead) <> BytesRead then
          Exit;

        if CompareByte(SourceBuffer, DestBuffer, BytesRead) <> 0 then
          Exit;
      end;

      FreeAndNil(DestStream);
      FreeAndNil(SourceStream);

      // Preserve the existing destination until the new copy is verified.
      if FileExists(ADestination) then
      begin
        if not RenameFile(ADestination, BackupFile) then
          Exit;
      end;

      // Activate the verified copy.
      if not RenameFile(TempFile, ADestination) then
      begin
        if FileExists(BackupFile) then
          RenameFile(BackupFile, ADestination);
        Exit;
      end;

      // Keep the previous destination until SetPortableMode
      // completes its INI verification.
      Result := True;
    except
      Result := False;
    end;
  finally
    FreeAndNil(SourceStream);
    FreeAndNil(DestStream);

    if FileExists(TempFile) then
      SysUtils.DeleteFile(TempFile);

    if not Result and FileExists(BackupFile) and
       not FileExists(ADestination) then
      RenameFile(BackupFile, ADestination);
  end;
end;

{ TAppConfig }

constructor TAppConfig.Create;
var
  Sections: TStringList;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FIniPath := GetIniFilePath;
  FPortableMode := IsPortableMode;
  FIniFile := TIniFile.Create(FIniPath);

  // Create default INI if it doesn't exist or is empty
  Sections := TStringList.Create;
  try
    FIniFile.ReadSections(Sections);
    if not FileExists(FIniPath) or (Sections.Count = 0) then
      CreateDefaultIni;
  finally
    Sections.Free;
  end;

  // Keep the stored mode synchronized with the actual INI location.
  FIniFile.WriteBool('main', 'portable_mode', FPortableMode);
  FIniFile.UpdateFile;

  LoadSettings;
end;

destructor TAppConfig.Destroy;
begin
  FIniFile.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TAppConfig.CreateDefaultIni;
begin
  // Version section
  FIniFile.WriteString(APP_FILE, 'version', APP_VERSION);

  // [main] section
  FIniFile.WriteString('main', 'language', '');
  FIniFile.WriteString('main', 'volume_level', 'medium');
  FIniFile.WriteBool('main', 'shortcut_prompted', False);
  FIniFile.WriteBool('main', 'autostart', False);
  FIniFile.WriteBool('main', 'notifications', True);
  FIniFile.WriteBool('main', 'sound', True);

  // [intervals] section
  FIniFile.WriteInteger('intervals', 'active', 15);

  // [idle] section
  FIniFile.WriteInteger('idle', 'threshold_mins', 30);
  FIniFile.WriteInteger('idle', 'interval_mins', 60);

  // [Network] section
  FIniFile.WriteString('Network', 'IpInfoToken', '');
  FIniFile.WriteInteger('Network', 'IpInfoCooldownSec', DEFAULT_IPINFO_COOLDOWN_SEC);
  FIniFile.WriteString('Network', 'IpInfoCooldownUntil', '0');

  // [advanced] section (hidden settings)
  FIniFile.WriteBool('advanced', 'log_enabled', False);

  // [state] section
  FIniFile.WriteString('state', 'geo_updated_unix', '0');
  FIniFile.WriteString('state', 'geo_fingerprint', '');

  FIniFile.UpdateFile;
end;

// Backward compatibility: the token used to live in [advanced] ipinfo_token.
// If [Network] IpInfoToken is empty and the legacy key holds a value,
// copy it into [Network] and persist immediately so it is never lost.
// The legacy key is left untouched (non-destructive).
procedure TAppConfig.MigrateLegacyIpInfoToken;
var
  LegacyToken: string;
begin
  if IpInfoToken <> '' then
    Exit;

  LegacyToken := Trim(FIniFile.ReadString('advanced', 'ipinfo_token', ''));
  if LegacyToken = '' then
    Exit;

  IpInfoToken := LegacyToken;
  FIniFile.WriteString('Network', 'IpInfoToken', IpInfoToken);
  FIniFile.UpdateFile;
end;

procedure TAppConfig.LoadSettings;
begin
  Language := FIniFile.ReadString('main', 'language', '');
  VolumeLevel := LowerCase(Trim(FIniFile.ReadString('main', 'volume_level', 'medium')));
  ShortcutPrompted := FIniFile.ReadBool('main', 'shortcut_prompted', False);
  Autostart := FIniFile.ReadBool('main', 'autostart', False);
  Notifications := FIniFile.ReadBool('main', 'notifications', True);
  Sound := FIniFile.ReadBool('main', 'sound', True);

  UpdateInterval := FIniFile.ReadInteger('intervals', 'active', 15);
  // Clamp to valid range: 0 (off) or 5-600 seconds.
  if (UpdateInterval > 0) and (UpdateInterval < 5) then
    UpdateInterval := 5;
  if UpdateInterval < 0 then UpdateInterval := 0;
  if UpdateInterval > 600 then UpdateInterval := 600;

  IdleThresholdMins := FIniFile.ReadInteger('idle', 'threshold_mins', 30);
  IdleIntervalMins := FIniFile.ReadInteger('idle', 'interval_mins', 60);

  // Remove the obsolete key from older INI files.
  if FIniFile.ValueExists('idle', 'enabled') then
  begin
    FIniFile.DeleteKey('idle', 'enabled');
    FIniFile.UpdateFile;
  end;

  // [Network]
  IpInfoToken := Trim(FIniFile.ReadString('Network', 'IpInfoToken', ''));
  MigrateLegacyIpInfoToken;

  IpInfoCooldownSec := FIniFile.ReadInteger('Network', 'IpInfoCooldownSec',
    DEFAULT_IPINFO_COOLDOWN_SEC);
  if IpInfoCooldownSec <= 0 then
    IpInfoCooldownSec := DEFAULT_IPINFO_COOLDOWN_SEC;

  // Stored as text: keeps full 64-bit range and avoids locale/format issues.
  IpInfoCooldownUntil := StrToInt64Def(
    Trim(FIniFile.ReadString('Network', 'IpInfoCooldownUntil', '0')), 0);
  if IpInfoCooldownUntil < 0 then
    IpInfoCooldownUntil := 0;

  // [state] - no key is written by default: "no saved time" must stay 0
  FGeoUpdatedUnix := StrToInt64Def(
    Trim(FIniFile.ReadString('state', 'geo_updated_unix', '0')), 0);
  if FGeoUpdatedUnix < 0 then
    FGeoUpdatedUnix := 0;
  FGeoFingerprint := Trim(FIniFile.ReadString('state', 'geo_fingerprint', ''));

  LogEnabled := FIniFile.ReadBool('advanced', 'log_enabled', False);

  CheckAndUpdateVersion;
end;

// Persists only the [Network] section. Used by the fetcher when a cooldown
// starts, so the deadline survives an application restart.
procedure TAppConfig.SaveNetworkSettings;
begin
  FLock.Acquire;
  try
    FIniFile.WriteString('Network', 'IpInfoToken', IpInfoToken);
    FIniFile.WriteInteger('Network', 'IpInfoCooldownSec', IpInfoCooldownSec);
    FIniFile.WriteString('Network', 'IpInfoCooldownUntil', IntToStr(IpInfoCooldownUntil));
    FIniFile.UpdateFile;
  finally
    FLock.Release;
  end;
end;

function TAppConfig.GetGeoUpdatedUnix: Int64;
begin
  FLock.Acquire;
  try
    Result := FGeoUpdatedUnix;
  finally
    FLock.Release;
  end;
end;

function TAppConfig.GetGeoFingerprint: string;
begin
  FLock.Acquire;
  try
    Result := FGeoFingerprint;
  finally
    FLock.Release;
  end;
end;

// Persists the time of the last real geodata update together with the
// fingerprint of that data, so both survive an application restart.
procedure TAppConfig.SaveGeoState(AUnix: Int64; const AFingerprint: string);
begin
  FLock.Acquire;
  try
    FGeoUpdatedUnix := AUnix;
    FGeoFingerprint := AFingerprint;
    FIniFile.WriteString('state', 'geo_updated_unix', IntToStr(AUnix));
    FIniFile.WriteString('state', 'geo_fingerprint', AFingerprint);
    FIniFile.UpdateFile;
  finally
    FLock.Release;
  end;
end;

procedure TAppConfig.SaveSettings;
begin
  FLock.Acquire;
  try
    FIniFile.WriteString('main', 'language', Language);
    FIniFile.WriteString('main', 'volume_level', VolumeLevel);
    FIniFile.WriteBool('main', 'shortcut_prompted', ShortcutPrompted);
    FIniFile.WriteBool('main', 'autostart', Autostart);
    FIniFile.WriteBool('main', 'notifications', Notifications);
    FIniFile.WriteBool('main', 'sound', Sound);
    FIniFile.WriteInteger('intervals', 'active', UpdateInterval);
    FIniFile.WriteInteger('idle', 'threshold_mins', IdleThresholdMins);
    FIniFile.WriteInteger('idle', 'interval_mins', IdleIntervalMins);

    // SaveNetworkSettings already contains its own lock, but a repeated Acquire
    // for the same section in one thread is safe (reentrant in Windows).
    // To avoid extra locking, duplicate the [Network] write here:
    FIniFile.WriteString('Network', 'IpInfoToken', IpInfoToken);
    FIniFile.WriteInteger('Network', 'IpInfoCooldownSec', IpInfoCooldownSec);
    FIniFile.WriteString('Network', 'IpInfoCooldownUntil', IntToStr(IpInfoCooldownUntil));

    FIniFile.WriteBool('advanced', 'log_enabled', LogEnabled);
    FIniFile.UpdateFile;
  finally
    FLock.Release;
  end;
end;

function TAppConfig.SetPortableMode(AEnabled: Boolean;
  out AUserDeclined: Boolean;
  const ADialogTitle, ADialogMessage, AYesText, ANoText,
  ACancelText: string): Boolean;
var
  SourceDir: string;
  DestDir: string;
  SourceLog: string;
  DestLog: string;
  DestIni: string;
  NewIniFile: TIniFile;
  OldIniFile: TIniFile;
  DialogResult: TModalResult;
  I: Integer;
  LogPrepared: Boolean;
begin
  AUserDeclined := False;
  Result := False;
  LogPrepared := False;

  if AEnabled = FPortableMode then
    Exit(True);

  if AEnabled then
    DestDir := IncludeTrailingPathDelimiter(GetAppDirectory)
  else
    DestDir := GetAppDataDirectory;

  if DestDir = '' then
    Exit;

  SourceDir := ExtractFileDir(FIniPath);
  DestIni := IncludeTrailingPathDelimiter(DestDir) +
    APP_FILE + '.ini';

  SourceLog := IncludeTrailingPathDelimiter(SourceDir) +
    'RidbowtTrayFlag.log';
  DestLog := IncludeTrailingPathDelimiter(DestDir) +
    'RidbowtTrayFlag.log';

  // Ask before overwriting existing destination files.
  if FileExists(DestIni) or FileExists(DestLog) then
  begin
    with CreateMessageDialog(
      ADialogMessage,
      mtConfirmation,
      [mbYes, mbNo, mbCancel]
    ) do
    try
      Caption := ADialogTitle;

      for I := 0 to ComponentCount - 1 do
        if Components[I] is TButton then
          case TButton(Components[I]).ModalResult of
            mrYes: TButton(Components[I]).Caption := AYesText;
            mrNo: TButton(Components[I]).Caption := ANoText;
            mrCancel: TButton(Components[I]).Caption := ACancelText;
          end;

      DialogResult := ShowModal;
    finally
      Free;
    end;

    case DialogResult of
      mrYes:
        ; // Continue with replacement.

      mrNo:
        begin
          AUserDeclined := True;
          OpenDocument(DestDir);
          Exit;
        end;

      mrCancel:
        begin
          AUserDeclined := True;
          Exit;
        end;
    end;
  end;

  FLock.Acquire;
  try
    try
      // Save all pending INI changes before copying.
      FIniFile.UpdateFile;

      // Copy and verify the INI file.
      if not CopyFileVerified(FIniPath, DestIni) then
        Exit;

      // Open, update and verify the INI file in the destination directory.
      NewIniFile := nil;
      try
        NewIniFile := TIniFile.Create(DestIni);
        NewIniFile.WriteBool('main', 'portable_mode', AEnabled);
        NewIniFile.UpdateFile;

        if NewIniFile.ReadBool('main', 'portable_mode', not AEnabled)
          <> AEnabled then
          raise Exception.Create('Portable mode verification failed');
      except
        FreeAndNil(NewIniFile);

        if FileExists(DestIni) then
          SysUtils.DeleteFile(DestIni);

        if FileExists(DestIni + '.replace') then
          RenameFile(DestIni + '.replace', DestIni);

        raise;
      end;

      // Move the log and switch its active path.
      if not LogMoveToPath(DestLog) then
      begin
        FreeAndNil(NewIniFile);

        if FileExists(DestIni) then
          SysUtils.DeleteFile(DestIni);

        if FileExists(DestIni + '.replace') then
          RenameFile(DestIni + '.replace', DestIni);

        Exit;
      end;

      LogPrepared := True;

      // Commit the log move before switching the active INI file.
      if not LogCommitMove(DestLog) then
      begin
        FreeAndNil(NewIniFile);

        if FileExists(DestIni) then
          SysUtils.DeleteFile(DestIni);

        if FileExists(DestIni + '.replace') then
          RenameFile(DestIni + '.replace', DestIni);

        LogRollbackMove(DestLog, SourceLog);
        LogPrepared := False;
        Exit;
      end;

      // The log move is committed. Switch the active INI file.
      OldIniFile := FIniFile;
      FIniFile := NewIniFile;
      NewIniFile := nil;

      FIniPath := DestIni;
      FPortableMode := AEnabled;

      LogPrepared := False;

      OldIniFile.Free;

      // The storage switch is complete.
      Result := True;

      // Remove the previous destination file on a best-effort basis.
      try
        if FileExists(DestIni + '.replace') then
          SysUtils.DeleteFile(DestIni + '.replace');

        if FileExists(DestLog + '.replace') then
          SysUtils.DeleteFile(DestLog + '.replace');
      except
        // Cleanup failure must not invalidate the completed switch.
      end;

      // Clean up the old storage on a best-effort basis.
      try
        if FileExists(SourceLog) then
          SysUtils.DeleteFile(SourceLog);

        if FileExists(SourceDir + PathDelim + APP_FILE + '.ini') then
          SysUtils.DeleteFile(
            SourceDir + PathDelim + APP_FILE + '.ini');

        // Remove the old storage directory if it is now empty.
        if AEnabled and DirectoryExists(SourceDir) then
          RemoveDir(SourceDir);
      except
        // Cleanup failure must not invalidate the completed switch.
      end;
    except
      if LogPrepared then
        LogRollbackMove(DestLog, SourceLog);

      Result := False;
    end;
  finally
    FLock.Release;
  end;
end;

procedure TAppConfig.CheckAndUpdateVersion;
var
  IniVersion: string;
begin
  IniVersion := FIniFile.ReadString(APP_FILE, 'version', '0.0.0');
  if IniVersion <> APP_VERSION then
  begin
    // Version mismatch - update it
    FIniFile.WriteString(APP_FILE, 'version', APP_VERSION);
    FIniFile.UpdateFile;
  end;
end;

end.