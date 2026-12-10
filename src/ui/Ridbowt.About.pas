unit Ridbowt.About;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, StdCtrls, ExtCtrls,
  Ridbowt.Translator, Ridbowt.GitHubReleaseChecker;

type
  TFormAbout = class(TForm)
  private
    FLogo: TImage;
    FTitleLabel: TLabel;
    FVersionLabel: TLabel;
    FInstalledVersionLabel: TLabel;
    FLatestVersionLabel: TLabel;
    FCheckUpdatesLabel: TLabel;
    FMessageLabel: TLabel;
    FReleaseChecker: TGitHubReleaseChecker;
    FReleaseCheckTimer: TTimer;
    FTranslator: TTranslator;

    FAppIconCaption: TLabel;
    FAppIconLink: TLabel;

    FProjectCaption: TLabel;
    FGitHubLink: TLabel;
    FTelegramLink: TLabel;

    FServicesCaption: TLabel;
    FIpifyLink: TLabel;
    FIpinfoLink: TLabel;
    FGeoJsLink: TLabel;
    FIpSep1: TLabel;
    FIpSep2: TLabel;
    FFlagsCaption: TLabel;
    FFlagIconsLink: TLabel;
    FSoundsCaption: TLabel;
    FSoundsLink: TLabel;

    FLicensesCaption: TLabel;
    FInterLicenseLink: TLabel;
    FTwemojiLicenseLink: TLabel;
    FLicSep: TLabel;

    FCloseButton: TPanel;

    procedure CloseClick(Sender: TObject);
    procedure LinkClick(Sender: TObject);
    procedure CheckUpdatesClick(Sender: TObject);
    procedure ReleaseCheckTimerTick(Sender: TObject);
    procedure LayoutServiceLinks;
    procedure LayoutLicenseLinks;
  public
    constructor CreateNew(AOwner: TComponent; Num: Integer); override;
    destructor Destroy; override;
    procedure Bind(ATranslator: TTranslator);
  end;

procedure ShowAbout(ATranslator: TTranslator);

implementation

uses
  LCLIntf, Math, Ridbowt.Themes, Ridbowt.Constants,
  Ridbowt.DarkControls, Ridbowt.Emoji, Ridbowt.Resources;

// SetForegroundWindow объявлена напрямую: модуль Windows здесь не нужен.
function WinSetForegroundWindow(hWnd: PtrUInt): LongBool; stdcall;
  external 'user32.dll' name 'SetForegroundWindow';

var
  GAboutForm: TFormAbout = nil;

procedure ShowAbout(ATranslator: TTranslator);
var
  F: TFormAbout;
begin
  // Окно уже открыто: показываем его, а не создаём второе
  if GAboutForm <> nil then
  begin
    if GAboutForm.WindowState = wsMinimized then
      GAboutForm.WindowState := wsNormal;
    GAboutForm.BringToFront;
    WinSetForegroundWindow(GAboutForm.Handle);
    Exit;
  end;

  F := TFormAbout.CreateNew(nil, 0);
  GAboutForm := F;
  try
    F.Bind(ATranslator);
    F.ShowModal;
  finally
    GAboutForm := nil;
    F.Free;
  end;
end;

function CompareVersionNumbers(const AVersion1, AVersion2: string): Integer;
var
  Parts1, Parts2: TStringList;
  I, N1, N2, Code: Integer;
begin
  Result := 0;
  Parts1 := TStringList.Create;
  Parts2 := TStringList.Create;
  try
    Parts1.StrictDelimiter := True;
    Parts1.Delimiter := '.';
    Parts1.DelimitedText := AVersion1;

    Parts2.StrictDelimiter := True;
    Parts2.Delimiter := '.';
    Parts2.DelimitedText := AVersion2;

    for I := 0 to Max(Parts1.Count, Parts2.Count) - 1 do
    begin
      N1 := 0;
      N2 := 0;

      if I < Parts1.Count then
      begin
        Val(Parts1[I], N1, Code);
        if Code <> 0 then
          Exit(0);
      end;

      if I < Parts2.Count then
      begin
        Val(Parts2[I], N2, Code);
        if Code <> 0 then
          Exit(0);
      end;

      if N1 > N2 then
        Exit(1);

      if N1 < N2 then
        Exit(-1);
    end;
  finally
    Parts1.Free;
    Parts2.Free;
  end;
end;

// Text shown on a link: the address without "https://" / "http://" and
// without a trailing "/". Display only: clicks use the full URL constants.
function DisplayUrl(const AUrl: string): string;
begin
  Result := AUrl;

  if Pos('https://', LowerCase(Result)) = 1 then
    Delete(Result, 1, 8)
  else if Pos('http://', LowerCase(Result)) = 1 then
    Delete(Result, 1, 7);

  if Pos('www.', LowerCase(Result)) = 1 then
    Delete(Result, 1, 4);

  if (Result <> '') and (Result[Length(Result)] = '/') then
    SetLength(Result, Length(Result) - 1);
end;

{ TFormAbout }

constructor TFormAbout.CreateNew(AOwner: TComponent; Num: Integer);
var
  LogoStream: TStream;

  // Ссылка: голубая, подчёркнутая, по клику открывает URL (по Tag)
  function MakeLink(const ACaption: string; ATop, ATag: Integer): TLabel;
  begin
    Result := TLabel.Create(Self);
    Result.Parent := Self;
    Result.Caption := ACaption;
    Result.Font.Name := 'Inter 18pt';
    Result.Font.Size := 10;
    Result.Font.Color := clSkyBlue;
    Result.Font.Underline := True;
    Result.Cursor := crHandPoint;
    Result.Left := 16;
    Result.Top := ATop;
    Result.Tag := ATag;
    Result.OnClick := @LinkClick;
  end;

  // Серая подпись над группой ссылок
  function MakeCaption(const ACaption: string; ATop: Integer): TLabel;
  begin
    Result := TLabel.Create(Self);
    Result.Parent := Self;
    Result.Caption := ACaption;
    Result.Font.Name := 'Inter 18pt';
    Result.Font.Size := 9;
    Result.Font.Color := THEME_DISABLED_TEXT;
    Result.Left := 16;
    Result.Top := ATop;
  end;

  // Тонкая линия между разделами: 1 px, цвет как у разделителей меню
  procedure AddLine(ATop: Integer);
  var
    Line: TPanel;
  begin
    Line := TPanel.Create(Self);
    Line.Parent := Self;
    Line.BevelOuter := bvNone;
    Line.Color := THEME_BORDER_COLOR;
    Line.SetBounds(16, ATop, ClientWidth - 32, 1);
  end;

begin
  inherited CreateNew(AOwner, Num);

  ShowHint := True;

  BorderStyle := bsDialog;
  Position := poScreenCenter;
  ShowInTaskBar := stAlways;
  Caption := 'About Ridbowt Tray Flag';
  Color := THEME_BG_COLOR;
  ClientWidth := 460;
  ClientHeight := 508;

  // Логотип слева сверху (resources\icons\about_logo.png рядом с .exe)
  FLogo := TImage.Create(Self);
  FLogo.Parent := Self;
  FLogo.SetBounds(16, 16, 48, 48);
  FLogo.Stretch := True;
  FLogo.Proportional := True;
  FLogo.Center := True;
  FLogo.Transparent := True;

  LogoStream := nil;
  try
    try
      LogoStream := OpenResourceStream('icons\about_logo.png');
      FLogo.Picture.LoadFromStream(LogoStream);
    except
      // нет логотипа или файл повреждён: окно открывается без него
    end;
  finally
    LogoStream.Free;
  end;

  FTitleLabel := TLabel.Create(Self);
  FTitleLabel.Parent := Self;
  FTitleLabel.Caption := 'Ridbowt Tray Flag';
  FTitleLabel.Font.Name := 'Inter 18pt SemiBold';
  FTitleLabel.Font.Size := 14;
  FTitleLabel.Font.Color := THEME_TEXT_COLOR;
  FTitleLabel.Left := 76;
  FTitleLabel.Top := 16;

  FVersionLabel := TLabel.Create(Self);
  FVersionLabel.Parent := Self;
  FVersionLabel.Caption := 'Version ' + APP_VERSION +
    ' (' + APP_RELEASE_DATE + ')';
  FVersionLabel.Font.Name := 'Inter 18pt';
  FVersionLabel.Font.Size := 10;
  FVersionLabel.Font.Color := THEME_DISABLED_TEXT;
  FVersionLabel.Left := 76;
  FVersionLabel.Top := 44;

  FInstalledVersionLabel := TLabel.Create(Self);
  FInstalledVersionLabel.Parent := Self;
  FInstalledVersionLabel.Caption := 'Installed version: ' + APP_VERSION;
  FInstalledVersionLabel.Font.Name := 'Inter 18pt';
  FInstalledVersionLabel.Font.Size := 9;
  FInstalledVersionLabel.Font.Color := THEME_TEXT_COLOR;
  FInstalledVersionLabel.Left := 16;
  FInstalledVersionLabel.Top := 70;

  FLatestVersionLabel := TLabel.Create(Self);
  FLatestVersionLabel.Parent := Self;
  FLatestVersionLabel.Caption := 'Latest version: checking...';
  FLatestVersionLabel.Font.Name := 'Inter 18pt';
  FLatestVersionLabel.Font.Size := 9;
  FLatestVersionLabel.Font.Color := THEME_DISABLED_TEXT;
  FLatestVersionLabel.Left := 16;
  FLatestVersionLabel.Top := 88;

  FCheckUpdatesLabel := TLabel.Create(Self);
  FCheckUpdatesLabel.Parent := Self;
  FCheckUpdatesLabel.Caption := '';
  FCheckUpdatesLabel.Font.Name := 'Inter 18pt';
  FCheckUpdatesLabel.Font.Size := 9;
  FCheckUpdatesLabel.Font.Color := clSkyBlue;
  FCheckUpdatesLabel.Font.Underline := True;
  FCheckUpdatesLabel.Cursor := crHandPoint;
  FCheckUpdatesLabel.Left := 270;
  FCheckUpdatesLabel.Top := 88;
  FCheckUpdatesLabel.OnClick := @CheckUpdatesClick;

  FMessageLabel := TLabel.Create(Self);
  FMessageLabel.Parent := Self;
  FMessageLabel.Caption := 'No developer message.';
  FMessageLabel.Font.Name := 'Inter 18pt';
  FMessageLabel.Font.Size := 9;
  FMessageLabel.Font.Color := THEME_DISABLED_TEXT;
  FMessageLabel.Font.Style := [fsItalic];
  FMessageLabel.Left := 16;
  FMessageLabel.Top := 106;
  FMessageLabel.AutoSize := False;
  FMessageLabel.Width := ClientWidth - 32;
  FMessageLabel.Height := 18;
  FMessageLabel.WordWrap := False;

  // Section 1: project links
  FProjectCaption := MakeCaption('Project', 116);
  FGitHubLink := MakeLink(URL_GITHUB, 134, 1);
  FTelegramLink := MakeLink(URL_TELEGRAM, 158, 2);

  AddLine(208);

  // Section 2: IP services (three links in one row) and resources
  FServicesCaption := MakeCaption('IP services', 196);
  FIpifyLink := MakeLink(URL_IPIFY, 214, 3);
  FIpinfoLink := MakeLink(URL_IPINFO, 214, 4);
  FGeoJsLink := MakeLink(URL_GEOJS, 214, 5);

  // Separators between the links. Horizontal positions are set later in
  // LayoutServiceLinks, once the captions (and their widths) are known.
  FIpSep1 := MakeCaption('|', 214);
  FIpSep2 := MakeCaption('|', 214);
  FIpSep1.Font.Size := 10;
  FIpSep2.Font.Size := 10;

  FAppIconCaption := MakeCaption('Application icon', 242);
  FAppIconLink := MakeLink('Icon made by Freepik from Flaticon', 260, 10);

  FFlagsCaption := MakeCaption('Flag icons', 288);
  FFlagIconsLink := MakeLink(URL_FLAG_ICONS, 306, 6);

  FSoundsCaption := MakeCaption('Sounds', 334);
  FSoundsLink := MakeLink(URL_SOUNDS, 352, 7);

  AddLine(402);

  // Section 3: licenses in one row (license names are not translated)
  FLicensesCaption := MakeCaption('Licenses', 390);
  FInterLicenseLink := MakeLink('Inter Font License', 408, 8);
  FTwemojiLicenseLink := MakeLink('Twemoji Emoji License', 408, 9);

  // Separator; horizontal position is set in LayoutLicenseLinks.
  FLicSep := MakeCaption('|', 408);
  FLicSep.Font.Size := 10;

  // Shift all sections below the update information down by 20 pixels.
  FProjectCaption.Top := FProjectCaption.Top + 20;
  FGitHubLink.Top := FGitHubLink.Top + 20;
  FTelegramLink.Top := FTelegramLink.Top + 20;

  FServicesCaption.Top := FServicesCaption.Top + 20;
  FIpifyLink.Top := FIpifyLink.Top + 20;
  FIpinfoLink.Top := FIpinfoLink.Top + 20;
  FGeoJsLink.Top := FGeoJsLink.Top + 20;
  FIpSep1.Top := FIpSep1.Top + 20;
  FIpSep2.Top := FIpSep2.Top + 20;

  FAppIconCaption.Top := FAppIconCaption.Top + 20;
  FAppIconLink.Top := FAppIconLink.Top + 20;
  FFlagsCaption.Top := FFlagsCaption.Top + 20;
  FFlagIconsLink.Top := FFlagIconsLink.Top + 20;
  FSoundsCaption.Top := FSoundsCaption.Top + 20;
  FSoundsLink.Top := FSoundsLink.Top + 20;

  FLicensesCaption.Top := FLicensesCaption.Top + 20;
  FInterLicenseLink.Top := FInterLicenseLink.Top + 20;
  FTwemojiLicenseLink.Top := FTwemojiLicenseLink.Top + 20;
  FLicSep.Top := FLicSep.Top + 20;

  FCloseButton := CreateDarkButton(Self, 'Close', @CloseClick,
    ClientWidth - 90 - 16, ClientHeight - 40, 90, RGBToColor(96, 104, 115));

  FReleaseChecker := nil;
  FTranslator := nil;

  FReleaseCheckTimer := TTimer.Create(Self);
  FReleaseCheckTimer.Enabled := False;
  FReleaseCheckTimer.Interval := 250;
  FReleaseCheckTimer.OnTimer := @ReleaseCheckTimerTick;
end;

destructor TFormAbout.Destroy;
begin
  if FReleaseCheckTimer <> nil then
    FReleaseCheckTimer.Enabled := False;

  FreeAndNil(FReleaseChecker);

  inherited Destroy;
end;

procedure TFormAbout.Bind(ATranslator: TTranslator);
begin
  FTranslator := ATranslator;

  Caption := StripEmoji(ATranslator.Get('about_title'));
  FVersionLabel.Caption := ATranslator.Get('about_version_prefix') +
    APP_VERSION + ' (' + APP_RELEASE_DATE + ')';

  FInstalledVersionLabel.Caption :=
    ATranslator.Get('about_installed_version') + ': ' + APP_VERSION;

  FLatestVersionLabel.Caption :=
    ATranslator.Get('about_latest_version') + ': ' +
    ATranslator.Get('about_not_available');

  FLatestVersionLabel.Font.Style := [fsItalic];
  FLatestVersionLabel.Font.Color := THEME_DISABLED_TEXT;

  FMessageLabel.Caption := ATranslator.Get('about_no_message');
  SetLabelEmoji(FCheckUpdatesLabel, ATranslator.Get('about_check_updates'));

  SetPanelEmoji(FCloseButton, ATranslator.Get('btn_close'));

  FProjectCaption.Caption := ATranslator.Get('about_project');
  FLicensesCaption.Caption := ATranslator.Get('about_licenses');
  FServicesCaption.Caption := ATranslator.Get('about_services');
  FAppIconCaption.Caption := ATranslator.Get('about_app_icon');
  SetLabelEmoji(FAppIconLink, '🎨 ' + ATranslator.Get('about_app_icon_credit'));
  FFlagsCaption.Caption := ATranslator.Get('about_flags');
  FSoundsCaption.Caption := ATranslator.Get('about_sounds');

  SetLabelEmoji(FGitHubLink, '⭐ ' + URL_GITHUB);
  SetLabelEmoji(FTelegramLink, '🛩️ ' + URL_TELEGRAM);

  LayoutServiceLinks;
  SetLabelEmoji(FFlagIconsLink, '🏳️ ' + URL_FLAG_ICONS);
  SetLabelEmoji(FSoundsLink, '🔊 ' + URL_SOUNDS);

  LayoutLicenseLinks;

  FGitHubLink.Hint := ATranslator.Get('about_hint_github');
  FTelegramLink.Hint := ATranslator.Get('about_hint_telegram');
  FIpifyLink.Hint := ATranslator.Get('about_hint_ipify');
  FIpinfoLink.Hint := ATranslator.Get('about_hint_ipinfo');
  FGeoJsLink.Hint := ATranslator.Get('about_hint_geojs');
  FAppIconLink.Hint := ATranslator.Get('about_hint_icon_credit');
  FFlagIconsLink.Hint := ATranslator.Get('about_hint_flags');
  FSoundsLink.Hint := ATranslator.Get('about_hint_sounds');
  FInterLicenseLink.Hint := ATranslator.Get('about_hint_inter_license');
  FTwemojiLicenseLink.Hint := ATranslator.Get('about_hint_twemoji_license');

  FGitHubLink.ShowHint := True;
  FTelegramLink.ShowHint := True;
  FIpifyLink.ShowHint := True;
  FIpinfoLink.ShowHint := True;
  FGeoJsLink.ShowHint := True;
  FAppIconLink.ShowHint := True;
  FFlagIconsLink.ShowHint := True;
  FSoundsLink.ShowHint := True;
  FInterLicenseLink.ShowHint := True;
  FTwemojiLicenseLink.ShowHint := True;

end;

// Puts ipify | ipinfo | GeoJS in one row. Widths are measured from the real
// caption text, so the row does not depend on the length of the URLs.
procedure TFormAbout.LayoutServiceLinks;
const
  START_X  = 16;
  SEP_GAP  = 10;   // space on each side of a separator
var
  X: Integer;

  procedure Fit(ALabel: TLabel);
  begin
    Canvas.Font.Assign(ALabel.Font);
    ALabel.AutoSize := False;
    ALabel.Width := Canvas.TextWidth(ALabel.Caption) + 2;
    ALabel.Height := Canvas.TextHeight('Hg');
  end;

begin
  // 1. ipify, with the icon in front. Fit first (height is needed to
  // center the icon), then place icon + text, then measure again because
  // the caption may have changed (icon text removed, or kept as a fallback).
  FIpifyLink.Caption := DisplayUrl(URL_IPIFY);
  Fit(FIpifyLink);
  FIpifyLink.Left := START_X;
  SetLabelEmoji(FIpifyLink, '📶 ' + DisplayUrl(URL_IPIFY));
  Fit(FIpifyLink);
  X := FIpifyLink.Left + FIpifyLink.Width + SEP_GAP;

  // separator 1
  Fit(FIpSep1);
  FIpSep1.Left := X;
  X := X + FIpSep1.Width + SEP_GAP;

  // 2. ipinfo
  FIpinfoLink.Caption := DisplayUrl(URL_IPINFO);
  Fit(FIpinfoLink);
  FIpinfoLink.Left := X;
  SetLabelEmoji(FIpinfoLink, '📶 ' + DisplayUrl(URL_IPINFO));
  Fit(FIpinfoLink);
  X := FIpinfoLink.Left + FIpinfoLink.Width + SEP_GAP;

  // separator 2
  Fit(FIpSep2);
  FIpSep2.Left := X;
  X := X + FIpSep2.Width + SEP_GAP;

  // 3. GeoJS
  FGeoJsLink.Caption := DisplayUrl(URL_GEOJS);
  Fit(FGeoJsLink);
  FGeoJsLink.Left := X;
  SetLabelEmoji(FGeoJsLink, '📶 ' + DisplayUrl(URL_GEOJS));
  Fit(FGeoJsLink);
end;

// Puts "Inter Font License | Twemoji Emoji License" in one row. Each link
// keeps its own icon; widths are measured from the real caption text.
procedure TFormAbout.LayoutLicenseLinks;
const
  START_X = 16;
  SEP_GAP = 10;   // space on each side of the separator
var
  X: Integer;

  procedure Fit(ALabel: TLabel);
  begin
    Canvas.Font.Assign(ALabel.Font);
    ALabel.AutoSize := False;
    ALabel.Width := Canvas.TextWidth(ALabel.Caption) + 2;
    ALabel.Height := Canvas.TextHeight('Hg');
  end;

begin
  // 1. Inter: size first (the icon is centered by height), place the
  // label, let SetLabelEmoji put the icon in front, then measure again
  // because the caption may have changed.
  FInterLicenseLink.Caption := 'Inter Font License';
  Fit(FInterLicenseLink);
  FInterLicenseLink.Left := START_X;
  SetLabelEmoji(FInterLicenseLink, '🔤 Inter Font License');
  Fit(FInterLicenseLink);
  X := FInterLicenseLink.Left + FInterLicenseLink.Width + SEP_GAP;

  // separator
  Fit(FLicSep);
  FLicSep.Left := X;
  X := X + FLicSep.Width + SEP_GAP;

  // 2. Twemoji, same steps, its own icon
  FTwemojiLicenseLink.Caption := 'Twemoji Emoji License';
  Fit(FTwemojiLicenseLink);
  FTwemojiLicenseLink.Left := X;
  SetLabelEmoji(FTwemojiLicenseLink, '😀 Twemoji Emoji License');
  Fit(FTwemojiLicenseLink);
end;

procedure TFormAbout.CheckUpdatesClick(Sender: TObject);
begin
  // Do not start another request while the previous one is active.
  if FReleaseChecker <> nil then
    Exit;

  FCheckUpdatesLabel.Enabled := False;

  FLatestVersionLabel.Caption :=
    FTranslator.Get('about_latest_version') + ': ' +
    FTranslator.Get('about_checking');

  FLatestVersionLabel.Font.Style := [fsItalic];
  FLatestVersionLabel.Font.Color := THEME_DISABLED_TEXT;
  FLatestVersionLabel.Hint := '';
  FLatestVersionLabel.ShowHint := False;

  FMessageLabel.Caption := FTranslator.Get('about_no_message');
  FMessageLabel.Font.Style := [fsItalic];
  FMessageLabel.Font.Color := THEME_DISABLED_TEXT;

  FReleaseChecker := TGitHubReleaseChecker.Create;
  FReleaseCheckTimer.Enabled := True;
end;

procedure TFormAbout.ReleaseCheckTimerTick(Sender: TObject);
var
  LatestVersion: string;
  ReleaseNotes: string;
  MessageText: string;
  ErrorText: string;
begin
  if (FReleaseChecker = nil) or
     not FReleaseChecker.TakeResult(
       LatestVersion, ReleaseNotes, MessageText, ErrorText) then
    Exit;

  FReleaseCheckTimer.Enabled := False;

  // Release the completed thread before allowing another check.
  FreeAndNil(FReleaseChecker);
  FCheckUpdatesLabel.Enabled := True;

  // Clear the previous release tooltip.
  FLatestVersionLabel.Hint := '';
  FLatestVersionLabel.ShowHint := False;

  if (ErrorText <> '') or (LatestVersion = '') then
  begin
    FLatestVersionLabel.Caption :=
      FTranslator.Get('about_latest_version') + ': ' +
      FTranslator.Get('about_not_available');

    FLatestVersionLabel.Font.Style := [fsItalic];
    FLatestVersionLabel.Font.Color := THEME_DISABLED_TEXT;

    FMessageLabel.Caption := FTranslator.Get('about_no_message');
    FMessageLabel.Font.Style := [fsItalic];
    FMessageLabel.Font.Color := THEME_DISABLED_TEXT;
    Exit;
  end;

  FLatestVersionLabel.Caption :=
    FTranslator.Get('about_latest_version') + ': ' + LatestVersion;

  FLatestVersionLabel.Font.Style := [];
  FLatestVersionLabel.Font.Color := THEME_TEXT_COLOR;

  if CompareVersionNumbers(LatestVersion, APP_VERSION) > 0 then
  begin
    FLatestVersionLabel.Font.Style := [fsBold];

    // Show release notes when a newer version is available.
    FLatestVersionLabel.Hint := ReleaseNotes;
    FLatestVersionLabel.ShowHint := ReleaseNotes <> '';
  end;

  if Trim(MessageText) <> '' then
  begin
    FMessageLabel.Caption := Trim(MessageText);
    FMessageLabel.Font.Style := [];
    FMessageLabel.Font.Color := THEME_TEXT_COLOR;
  end
  else
  begin
    FMessageLabel.Caption := FTranslator.Get('about_no_message');
    FMessageLabel.Font.Style := [fsItalic];
    FMessageLabel.Font.Color := THEME_DISABLED_TEXT;
  end;
end;

procedure TFormAbout.CloseClick(Sender: TObject);
begin
  Close;
end;

procedure TFormAbout.LinkClick(Sender: TObject);
var
  LicensePath: string;
  ResourceName: string;
begin
  case TLabel(Sender).Tag of
    1: OpenURL(URL_GITHUB);
    2: OpenURL(URL_TELEGRAM);
    3: OpenURL(URL_IPIFY);
    4: OpenURL(URL_IPINFO);
    5: OpenURL(URL_GEOJS);
    6: OpenURL(URL_FLAG_ICONS);
    7: OpenURL(URL_SOUNDS);
    8, 9:
      begin
        if TLabel(Sender).Tag = 8 then
          ResourceName := FILE_INTER_LICENSE
        else
          ResourceName := FILE_TWEMOJI_LICENSE;

        LicensePath := IncludeTrailingPathDelimiter(
          ExtractFilePath(ParamStr(0))) + ResourceName;

        if FileExists(LicensePath) then
        begin
          OpenDocument(LicensePath);
          Exit;
        end;

        LicensePath := ExtractResourceToTempFile(ResourceName);

        if LicensePath <> '' then
          OpenDocument(LicensePath);
      end;
    10: OpenURL(URL_APP_ICON);
  end;
end;

end.