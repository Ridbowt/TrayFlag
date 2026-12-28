unit Ridbowt.TrayController;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, ExtCtrls, Forms, Graphics, Types,
  Ridbowt.TrayMenu, Ridbowt.About, Ridbowt.Settings,
  Ridbowt.Config, Ridbowt.Translator,
  Ridbowt.FlagCache, Ridbowt.SoundManager,
  Ridbowt.IpFetcher, Ridbowt.IpWorker, Ridbowt.Autostart;

type
  TTrayController = class
  private
    FTrayIcon: TTrayIcon;
    FMenu: TFormTrayMenu;
    FConfig: TAppConfig;
    FTranslator: TTranslator;
    FPollTimer: TTimer;
    FWorker: TIpWorker;
    FMutex: NativeUInt;
    FLastTrayClick: QWord;
    FCurrentGeo: TIpGeoData;
    FHasGeo: Boolean;
    FLastCountry: string;
    FLastIconKey: string;

    function IsWarpIsp(const AIsp: string): Boolean;
    procedure RefreshTrayIcon(const ACountry, AIsp: string);
    procedure ShowStateIcon(const AIconCode: string);
    procedure CreateTrayIcon;
    procedure ApplyInitialSettings;
    procedure StartWorker;
    procedure RestartWorker;
    function Trunc16(const S: string): string;
    procedure BuildTooltip;
    procedure LocalizeMenu;
    procedure UpdateMenuItems;
    procedure ApplyGeo(const AData: TIpGeoData);
    procedure NotifyCountryChange(const ACode: string);
    procedure PollTimerEvent(Sender: TObject);
    procedure OpenInBrowser(const AUrl: string);

    procedure TrayIconMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);

    procedure OnClickUpdateIP(Sender: TObject);
    procedure OnClickSpeedtest(Sender: TObject);
    procedure OnClickDNSLeak(Sender: TObject);
    procedure OnClickBrowserDetails(Sender: TObject);
    procedure OnClickSettings(Sender: TObject);
    procedure OnClickAbout(Sender: TObject);
    procedure OnClickExit(Sender: TObject);
  public
    constructor Create;
    destructor Destroy; override;

    procedure Show;
  end;

implementation

uses
  {$IFDEF MSWINDOWS}Windows,{$ENDIF}
  DateUtils, LCLIntf, LCLType, Ridbowt.Constants, Ridbowt.Paths, Ridbowt.Logger,
  Ridbowt.Emoji;

const
  FLAGS_DIR       = 'resources\flags';
  STATE_ICON_OFFLINE = '274c';
  STATE_ICON_WARNING = '26a0';
  SOUNDS_DIR      = 'resources\sounds';
  I18N_DIR        = 'resources\i18n';

  POLL_INTERVAL_MS    = 250;
  TOOLTIP_MAX_LEN     = 120;
  TRAY_CLICK_GUARD_MS = 250;

  URL_SPEEDTEST   = 'https://www.speedtest.net/';
  URL_DNSLEAK     = 'https://www.dnsleaktest.com/';
  URL_IPINFO_BASE = 'https://ipinfo.io/';

  SINGLE_INSTANCE_MUTEX = 'RidbowtTrayFlag_SingleInstance_Mutex';

{ TTrayController }

constructor TTrayController.Create;
var
  AppDir, LangCode: string;
begin
  inherited Create;

  FMutex := 0;

  // Single-instance guard. Placed before anything is allocated: no config,
  // no logger, no tray icon yet - so an early Halt cannot leave open files
  // or a half-built UI. The OS releases the mutex handle on process exit.
  {$IFDEF MSWINDOWS}
  FMutex := NativeUInt(CreateMutex(nil, False, PChar(SINGLE_INSTANCE_MUTEX)));
  if (FMutex <> 0) and (GetLastError = ERROR_ALREADY_EXISTS) then
    Halt(0);
  {$ENDIF}

  FLastTrayClick := 0;
  FHasGeo := False;
  FLastCountry := 'xx';
  FCurrentGeo.State := nsUnknown;
  FWorker := nil;
  FPollTimer := nil;

  AppDir := IncludeTrailingPathDelimiter(GetAppDirectory);

  // Config
  FConfig := TAppConfig.Create;

  // Logger
  LoggerEnabled := FConfig.LogEnabled;
  LogInit;
  LogInfo('Ridbowt Tray Flag v' + APP_VERSION + ' starting...');

  // Translator
  FTranslator := TTranslator.Create(AppDir + I18N_DIR, 'en');

  LangCode := FConfig.Language;
  if LangCode = '' then
    LangCode := GetInitialLanguage('');

  FTranslator.LoadLanguage(LangCode);
  LogInfo('Language loaded: ' + FTranslator.CurrentLang);

  // Flag cache
  FlagCache := TFlagCache.Create(AppDir + FLAGS_DIR, False);

  // Sound manager
  InitSoundManager(AppDir + SOUNDS_DIR);

  case LowerCase(Trim(FConfig.VolumeLevel)) of
    '0':
      begin
        SoundEnabled := False;
        CurrentVolume := vlMedium;
      end;
    'low':
      begin
        SoundEnabled := True;
        CurrentVolume := vlLow;
      end;
    'high':
      begin
        SoundEnabled := True;
        CurrentVolume := vlHigh;
      end;
  else
    begin
      SoundEnabled := True;
      CurrentVolume := vlMedium;
    end;
  end;

  // UI
  CreateTrayIcon;
  ApplyInitialSettings;

  // Keep the startup shortcut pointing at the current EXE location,
  // so moving the portable folder does not break autostart.
  if FConfig.Autostart then
    SetAutostart(True);

  // Background IP fetching
  StartWorker;
end;

destructor TTrayController.Destroy;
begin
  // Stop polling first, then stop the worker (Terminate + WaitFor inside).
  FPollTimer.Free;
  FWorker.Free;

  FTrayIcon.Free;
  FMenu.Free;

  if FlagCache <> nil then
    FlagCache.Free;

  FreeSoundManager;
  FTranslator.Free;
  FConfig.Free;

  {$IFDEF MSWINDOWS}
  if FMutex <> 0 then
    CloseHandle(THandle(FMutex));
  {$ENDIF}

  inherited Destroy;
end;

procedure TTrayController.CreateTrayIcon;
begin
  FMenu := TFormTrayMenu.Create(nil);
  FMenu.BuildMenu;
  LocalizeMenu;

  // Индексы пунктов меню:
  // 0=IP, 1=City, 2=Provider (read-only)
  // 3=separator
  // 4=Update IP Now
  // 5=separator
  // 6=Speedtest, 7=DNS Leak, 8=Browser Details
  // 9=separator
  // 10=Settings, 11=About
  // 12=separator
  // 13=Exit
  FMenu.SetItemClick(4,  @OnClickUpdateIP);
  FMenu.SetItemClick(6,  @OnClickSpeedtest);
  FMenu.SetItemClick(7,  @OnClickDNSLeak);
  FMenu.SetItemClick(8,  @OnClickBrowserDetails);
  FMenu.SetItemClick(10, @OnClickSettings);
  FMenu.SetItemClick(11, @OnClickAbout);
  FMenu.SetItemClick(13, @OnClickExit);

  FTrayIcon := TTrayIcon.Create(nil);
  FTrayIcon.PopupMenu := nil;

  // Левый клик не открывает меню.
  FTrayIcon.OnClick := nil;
  FTrayIcon.OnDblClick := nil;

  // Правый клик открывает наше кастомное меню.
  FTrayIcon.OnMouseUp := @TrayIconMouseUp;
end;

procedure TTrayController.ApplyInitialSettings;
begin
  RefreshTrayIcon('xx', '');
  BuildTooltip;
end;

// Cloudflare/WARP is detected purely by the ISP name, case-insensitive.
// Covers: Cloudflare, Cloudflare, Inc., Cloudflare Inc, CLOUDFLARENET,
// Cloudflare WARP, WARP.
function TTrayController.IsWarpIsp(const AIsp: string): Boolean;
var
  S: string;
begin
  S := LowerCase(AIsp);
  Result := (Pos('cloudflare', S) > 0) or (Pos('warp', S) > 0);
end;

procedure TTrayController.RefreshTrayIcon(const ACountry, AIsp: string);
var
  Code, Key: string;
  Warp: Boolean;
  Bmp: Graphics.TBitmap;
  Sz, R, Cx, Cy: Integer;
begin
  Code := LowerCase(Trim(ACountry));
  if Code = '' then
    Code := 'xx';

  Warp := IsWarpIsp(AIsp);

  if Warp then
    Key := Code + '|warp'
  else
    Key := Code + '|plain';

  // Reassigning an identical icon on every poll makes the tray flicker,
  // so rebuild only when the flag or the indicator state actually changed.
  if Key = FLastIconKey then
    Exit;

  Sz := 32;
  Bmp := Graphics.TBitmap.Create;
  try
    // GetFlag returns a shared cached bitmap - never draw on it directly.
    Bmp.Assign(FlagCache.GetFlag(Code, Sz));

    if Warp then
    begin
      R := Sz div 5;          // 6 px radius on a 32 px flag
      Cx := Sz - R - 3;
      Cy := Sz - R - 3;
      Bmp.Canvas.Pen.Style := psSolid;
      Bmp.Canvas.Pen.Width := 2;
      Bmp.Canvas.Pen.Color := $00282828;    // dark outline
      Bmp.Canvas.Brush.Style := bsSolid;
      Bmp.Canvas.Brush.Color := $0000A5FF;  // orange
      Bmp.Canvas.Ellipse(Cx - R, Cy - R, Cx + R + 1, Cy + R + 1);
    end;

    // Preserve the cache's mask-based transparency.
    Bmp.TransparentColor := clFuchsia;
    Bmp.Transparent := True;

    FTrayIcon.Icon.Assign(Bmp);
    FLastIconKey := Key;

    if Warp then
      LogInfo('Tray icon: ' + Code + ', WARP indicator on (ISP: ' + AIsp + ')')
    else
      LogInfo('Tray icon: ' + Code + ', WARP indicator off');
  finally
    Bmp.Free;
  end;
end;

procedure TTrayController.ShowStateIcon(const AIconCode: string);
var
  G: TGraphic;
  Bmp: Graphics.TBitmap;
  Key: string;
begin
  Key := 'state|' + AIconCode;

  if Key = FLastIconKey then
    Exit;

  G := GetEmojiIcon(AIconCode, 32);
  if G <> nil then
  begin
    Bmp := Graphics.TBitmap.Create;
    try
      Bmp.Assign(G);
      FTrayIcon.Icon.Assign(Bmp);
      FLastIconKey := Key;
      LogInfo('Tray state icon: ' + AIconCode);
    finally
      Bmp.Free;
    end;
  end
  else
  begin
    RefreshTrayIcon('xx', '');
    FLastIconKey := Key;
    LogInfo('Failed to load tray state icon ' + AIconCode + ', fallback to xx');
  end;
end;

procedure TTrayController.RestartWorker;
begin
  FWorker.Free;
  FWorker := TIpWorker.Create(FConfig, FConfig.UpdateInterval);
  LogInfo('IP worker started, interval ' + IntToStr(FConfig.UpdateInterval) + ' s');
end;

procedure TTrayController.StartWorker;
begin
  RestartWorker;

  FPollTimer := TTimer.Create(nil);
  FPollTimer.Interval := POLL_INTERVAL_MS;
  FPollTimer.OnTimer := @PollTimerEvent;
  FPollTimer.Enabled := True;
end;

procedure TTrayController.PollTimerEvent(Sender: TObject);
var
  Data: TIpGeoData;
  Reason: TIpUpdateReason;
  WasInNetworkError: Boolean;
  PreviousCountry: string;
begin
  if FWorker = nil then
    Exit;

  if FWorker.TakePending(Data, Reason) then
  begin
    WasInNetworkError := FCurrentGeo.State in
      [nsGeoUnavailable, nsServicesDown, nsOffline];

    PreviousCountry := FLastCountry;

    ApplyGeo(Data);

    // Successful manual update: notify even if geodata did not change.
    // Do not duplicate the country-change notification.
    // Do not play this notification when recovering from a network error.
    if (Reason = iurManualForced) and (Data.ErrorMsg = '') and
      (not WasInNetworkError) and (FLastCountry = PreviousCountry) then
    begin
      PlaySoundEvent(stNotification);

      if FConfig.Notifications then
      begin
        FTrayIcon.BalloonTitle := FTranslator.Get('balloon_title');
        FTrayIcon.BalloonHint := FTranslator.Get('balloon_country_changed',
          ['city', FCurrentGeo.City, 'country', UpperCase(FCurrentGeo.CountryCode)]);
        FTrayIcon.BalloonFlags := bfInfo;
        FTrayIcon.ShowBalloonHint;
      end;
    end;
  end;
end;

procedure TTrayController.NotifyCountryChange(const ACode: string);
begin
  LogInfo('Notify: country changed to ' + UpperCase(ACode));

  PlaySoundEvent(stNotification);

  if FConfig.Notifications then
  begin
    FTrayIcon.BalloonTitle := FTranslator.Get('balloon_title');
    FTrayIcon.BalloonHint := FTranslator.Get('balloon_country_changed',
      ['city', FCurrentGeo.City, 'country', UpperCase(ACode)]);
    FTrayIcon.BalloonFlags := bfInfo;
    FTrayIcon.ShowBalloonHint;
  end;
end;

procedure TTrayController.ApplyGeo(const AData: TIpGeoData);
var
  Code: string;
  WasOffline: Boolean;
begin
  WasOffline := FHasGeo and (FCurrentGeo.State = nsOffline);

  FCurrentGeo := AData;
  FHasGeo := True;

  // Play alert only when entering the offline state.
  if (AData.State = nsOffline) and not WasOffline then
    PlaySoundEvent(stAlert);

  if AData.ErrorMsg <> '' then
    LogInfo('IP fetch: ' + AData.ErrorMsg);

  Code := LowerCase(Trim(AData.CountryCode));

  // Show a dedicated icon for network and geodata errors.
  // Keep FLastCountry unchanged so a later country change is detected.
  case AData.State of
    nsOffline:
      begin
        ShowStateIcon(STATE_ICON_OFFLINE);
        UpdateMenuItems;
        BuildTooltip;
        Exit;
      end;

    nsServicesDown, nsGeoUnavailable:
      begin
        ShowStateIcon(STATE_ICON_WARNING);
        UpdateMenuItems;
        BuildTooltip;
        Exit;
      end;
  end;

  // The icon depends on the country AND on the WARP indicator, so it is
  // refreshed outside the country-change gate below: WARP can toggle while
  // the country, city and IP all stay the same.
  if (Code <> '') and (Code <> 'xx') then
    RefreshTrayIcon(Code, AData.Isp)
  else
    RefreshTrayIcon(FLastCountry, AData.Isp);

  // On failure keep the flag already shown - do not reset to unknown.
  if (Code <> '') and (Code <> 'xx') then
  begin
    if Code <> FLastCountry then
    begin
      LogInfo('Flag: ' + UpperCase(Code) + ', source: ' + AData.Source +
        ', ip: ' + AData.Ip);

      // No sound/balloon on the very first fix after startup.
      if FLastCountry <> 'xx' then
        NotifyCountryChange(Code);

      FLastCountry := Code;
    end;
  end;

  UpdateMenuItems;
  BuildTooltip;
end;

function TTrayController.Trunc16(const S: string): string;
begin
  if Length(S) > 16 then
    Result := Copy(S, 1, 13) + '...'
  else
    Result := S;
end;

procedure TTrayController.BuildTooltip;
var
  Lines: TStringList;
  Updated: Int64;
  UpdatedDate: TDateTime;
  MonthNumber: Word;
  MonthName, MonthKey, TimeText: string;

  procedure Add(const S: string);
  begin
    Lines.Add(Trunc16(S));
  end;

begin
  if FHasGeo then
  begin
    case FCurrentGeo.State of
      nsOffline:
        begin
          FTrayIcon.Hint := FTranslator.Get('tooltip_offline');
          Exit;
        end;

      nsServicesDown:
        begin
          FTrayIcon.Hint := FTranslator.Get('tooltip_services_down');
          Exit;
        end;

      nsGeoUnavailable:
        begin
          Lines := TStringList.Create;
          try
            Lines.Add(FCurrentGeo.Ip);
            Lines.Add(FTranslator.Get('tooltip_geo_unavailable'));
            FTrayIcon.Hint := Lines.Text;
          finally
            Lines.Free;
          end;
          Exit;
        end;
    end;
  end;

  if not FHasGeo then
  begin
    FTrayIcon.Hint := FTranslator.Get('initializing_tooltip');
    Exit;
  end;

  if (FCurrentGeo.Ip = '') or (FCurrentGeo.Ip = 'N/A') then
  begin
    FTrayIcon.Hint := FTranslator.Get('tooltip_no_connection');
    Exit;
  end;

  Lines := TStringList.Create;
  try
    Add(FCurrentGeo.Ip);
    Add(FCurrentGeo.City + ', ' + FCurrentGeo.CountryCode);

    if (FCurrentGeo.Isp <> '') and (FCurrentGeo.Isp <> 'N/A') then
      Add(FCurrentGeo.Isp);

    // Use the selected application language for the month name.
    Updated := FConfig.GetGeoUpdatedUnix;
    if (FCurrentGeo.Source <> '') and (Updated > 0) then
    begin
      UpdatedDate := UniversalTimeToLocal(UnixToDateTime(Updated));
      MonthNumber := MonthOf(UpdatedDate);
      MonthKey := 'month_' + Format('%.2d', [MonthNumber]);
      MonthName := FTranslator.Get(MonthKey);

      TimeText := FormatDateTime('dd', UpdatedDate) + ' ' +
        MonthName + ' ' + FormatDateTime('hh:nn:ss', UpdatedDate);

      Lines.Add(FTranslator.Get('tooltip_updated', ['time', TimeText]));
    end;

    FTrayIcon.Hint := Lines.Text;
  finally
    Lines.Free;
  end;
end;

procedure TTrayController.OpenInBrowser(const AUrl: string);
begin
  LogInfo('Open browser: ' + AUrl);
  if not OpenDocument(AUrl) then
    LogInfo('Failed to open browser: ' + AUrl);
end;

procedure TTrayController.LocalizeMenu;
begin
  if FMenu = nil then
    Exit;

  FMenu.SetItemCaption(0, FTranslator.Get('menu_ip_wait'));
  FMenu.SetItemCaption(1, FTranslator.Get('menu_city_wait'));
  FMenu.SetItemCaption(2, FTranslator.Get('menu_provider_wait'));
  FMenu.SetItemCaption(4, FTranslator.Get('menu_update_ip'));
  FMenu.SetItemCaption(6, FTranslator.Get('menu_speedtest'));
  FMenu.SetItemCaption(7, FTranslator.Get('menu_dnsleak'));
  FMenu.SetItemCaption(8, FTranslator.Get('menu_details'));
  FMenu.SetItemCaption(10, FTranslator.Get('menu_settings'));
  FMenu.SetItemCaption(11, FTranslator.Get('menu_about'));
  FMenu.SetItemCaption(13, FTranslator.Get('menu_exit'));
end;

procedure TTrayController.UpdateMenuItems;
var
  IpText, CityText, ProviderText: string;
begin
  if (FMenu = nil) or (not FHasGeo) then
    Exit;

  case FCurrentGeo.State of
    nsOffline, nsServicesDown:
      begin
        IpText := 'N/A';
        CityText := 'N/A';
        ProviderText := 'N/A';
      end;

    nsGeoUnavailable:
      begin
        IpText := FCurrentGeo.Ip;
        if IpText = '' then
          IpText := 'N/A';

        CityText := 'N/A';
        ProviderText := 'N/A';
      end;
  else
    begin
      IpText := FCurrentGeo.Ip;
      CityText := FCurrentGeo.City + ', ' + FCurrentGeo.CountryCode;
      ProviderText := FCurrentGeo.Isp;
    end;
  end;

  // Indices match BuildMenu: 0=IP, 1=City, 2=Provider
  FMenu.SetItemCaption(0, FTranslator.Get('menu_ip_prefix') + IpText);
  FMenu.SetItemCaption(1, FTranslator.Get('menu_city_prefix') + CityText);
  FMenu.SetItemCaption(2, FTranslator.Get('menu_provider_prefix') +
    ProviderText);
end;

procedure TTrayController.TrayIconMouseUp(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  P: TPoint;
  NowTick: QWord;
begin
  if Button = mbLeft then
  begin
    OnClickUpdateIP(Sender);
    Exit;
  end;

  if Button <> mbRight then
    Exit;

  // Защита от двойного срабатывания LCL
  NowTick := GetTickCount64;
  if (FLastTrayClick <> 0) and (NowTick - FLastTrayClick < TRAY_CLICK_GUARD_MS) then
    Exit;

  FLastTrayClick := NowTick;

  if FMenu = nil then
    Exit;

  {$IFDEF MSWINDOWS}
  GetCursorPos(P);
  {$ELSE}
  P := Screen.MousePos;
  {$ENDIF}

  FMenu.ShowMenu(P.X, P.Y);
end;

{ --- Click handlers --- }

procedure TTrayController.OnClickUpdateIP(Sender: TObject);
begin
  LogSeparator;
  LogInfo('Update IP requested (forced)');
  if FWorker <> nil then
    FWorker.RequestForceUpdate;
end;

procedure TTrayController.OnClickSpeedtest(Sender: TObject);
begin
  OpenInBrowser(URL_SPEEDTEST);
end;

procedure TTrayController.OnClickDNSLeak(Sender: TObject);
begin
  OpenInBrowser(URL_DNSLEAK);
end;

procedure TTrayController.OnClickBrowserDetails(Sender: TObject);
var
  Url: string;
begin
  Url := URL_IPINFO_BASE;

  if FHasGeo and (FCurrentGeo.Ip <> '') and (FCurrentGeo.Ip <> 'N/A') then
    Url := URL_IPINFO_BASE + FCurrentGeo.Ip;

  OpenInBrowser(Url);
end;

procedure TTrayController.OnClickSettings(Sender: TObject);
var
  OldLang: string;
  OldInterval, OldIdleThr, OldIdleInt: Integer;
begin
  LogInfo('Settings clicked');

  OldLang := FTranslator.CurrentLang;
  OldInterval := FConfig.UpdateInterval;
  OldIdleThr := FConfig.IdleThresholdMins;
  OldIdleInt := FConfig.IdleIntervalMins;

  ShowSettings(FConfig, IncludeTrailingPathDelimiter(GetAppDirectory) + I18N_DIR,
    FTranslator);

  // Apply logging toggle immediately, without restarting the application.
  LoggerEnabled := FConfig.LogEnabled;

  // Sound globals are read at play time, so they apply without restart.
  case LowerCase(Trim(FConfig.VolumeLevel)) of
    '0':
      begin
        SoundEnabled := False;
        CurrentVolume := vlMedium;
      end;
    'low':
      begin
        SoundEnabled := True;
        CurrentVolume := vlLow;
      end;
    'high':
      begin
        SoundEnabled := True;
        CurrentVolume := vlHigh;
      end;
  else
    begin
      SoundEnabled := True;
      CurrentVolume := vlMedium;
    end;
  end;

  // Language: reload dictionaries and repaint all translatable UI.
  if (FConfig.Language <> '') and (FConfig.Language <> OldLang) then
  begin
    FTranslator.LoadLanguage(FConfig.Language);
    LocalizeMenu;
    UpdateMenuItems;
    BuildTooltip;
    LogInfo('Language switched to ' + FTranslator.CurrentLang);
  end;

  // Polling/idle: the worker reads these only at creation, so rebuild it.
  if (FConfig.UpdateInterval <> OldInterval) or
     (FConfig.IdleThresholdMins <> OldIdleThr) or
     (FConfig.IdleIntervalMins <> OldIdleInt) then
    RestartWorker;
end;

procedure TTrayController.OnClickAbout(Sender: TObject);
begin
  LogInfo('About clicked');
  ShowAbout(FTranslator);
end;

procedure TTrayController.OnClickExit(Sender: TObject);
begin
  LogInfo('Exit clicked');
  Application.Terminate;
end;

procedure TTrayController.Show;
begin
  FTrayIcon.Visible := True;
  LogInfo('Tray icon shown');
end;

end.