unit Ridbowt.Settings;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Forms, Controls, Graphics, StdCtrls, Spin, ExtCtrls,
  Ridbowt.Config, Ridbowt.Translator, Ridbowt.Autostart, LCLType;

type
  TFormSettings = class(TForm)
  private
    FLangLabel: TLabel;
    FIntervalLabel: TLabel;
    FIdleThresholdLabel: TLabel;
    FTokenLabel: TLabel;
    FTokenLinkLabel: TLabel;
    FVolumeLabel: TLabel;
    FNoteLabel: TLabel;
    FLangCombo: TComboBox;
    FVolumeCombo: TComboBox;
    FIntervalSpin: TSpinEdit;
    FNotifyCheck: TCheckBox;
    FAutoCheck: TCheckBox;
    FLogCheck: TCheckBox;
    FPortableCheck: TCheckBox;
    FNotifyCheckLabel: TLabel;
    FAutoCheckLabel: TLabel;
    FLogCheckLabel: TLabel;
    FLogFileLabel: TLabel;
    FPortableCheckLabel: TLabel;
    FIdleThresholdSpin: TSpinEdit;
    FIntervalValue: TEdit;
    FIdleThresholdValue: TEdit;
    FTokenEdit: TEdit;
    FTokenToggle: TImage;
    FOkButton: TPanel;
    FCancelButton: TPanel;
    FConfig: TAppConfig;
    FTranslator: TTranslator;
    FI18nDir: string;
    FLangValue: TLabel;
    FVolumeValue: TLabel;
    FPopupForm: TPanel;
    FPopupTimer: TTimer;
    FPopupDisplay: TControl;
    FPopupList: TListBox;
    FPopupTarget: TComboBox;
    FHotIndex: Integer;
    procedure PopulateLanguages;
    procedure SetHintForControlTree(AControl: TControl;
      const AHint: string);    
    procedure ComboFieldClick(Sender: TObject);
    procedure PopupDrawItem(Control: TWinControl; Index: Integer;
      ARect: TRect; State: TOwnerDrawState);
    procedure PopupMouseMove(Sender: TObject; Shift: TShiftState;
      X, Y: Integer);
    procedure PopupMouseLeave(Sender: TObject);
    procedure PopupItemClick(Sender: TObject);
    procedure PopupDeactivate(Sender: TObject);
    procedure ClosePopup;
    procedure PopupTimerTick(Sender: TObject);
    procedure NumericEditChange(Sender: TObject);
    procedure NumericEditExit(Sender: TObject);
    procedure NumericArrowClick(Sender: TObject);
    procedure CheckLabelClick(Sender: TObject);
    procedure OkClick(Sender: TObject);
    procedure LogFileClick(Sender: TObject);
    procedure TokenLinkClick(Sender: TObject);
    procedure CancelClick(Sender: TObject);
    procedure TokenToggleClick(Sender: TObject);
    procedure UpdateTokenToggleIcon;
  protected
    procedure DoShow; override;
    procedure MakeVisibleAfterPaint(Data: PtrInt);
  public
    constructor CreateNew(AOwner: TComponent; Num: Integer); override;
    procedure Bind(AConfig: TAppConfig; const AI18nDir: string;
      ATranslator: TTranslator);
  end;

procedure ShowSettings(AConfig: TAppConfig; const AI18nDir: string;
  ATranslator: TTranslator);

implementation

uses
  LCLIntf, Dialogs, Ridbowt.Themes, Ridbowt.DarkControls, Ridbowt.Emoji,
  Ridbowt.Resources, Ridbowt.Paths, Ridbowt.Constants;

// SetForegroundWindow объявлена напрямую: модуль Windows здесь не нужен,
// он переопределяет TRect и Point и ломает заголовки методов ниже.
function WinSetForegroundWindow(hWnd: PtrUInt): LongBool; stdcall;
  external 'user32.dll' name 'SetForegroundWindow';

function WinGetAsyncKeyState(vKey: LongInt): SmallInt; stdcall;
  external 'user32.dll' name 'GetAsyncKeyState';

function WinGetWindowLongPtr(hWnd: PtrUInt;
  nIndex: LongInt): PtrInt; stdcall;
  external 'user32.dll' name 'GetWindowLongPtrW';

function WinSetWindowLongPtr(hWnd: PtrUInt;
  nIndex: LongInt; dwNewLong: PtrInt): PtrInt; stdcall;
  external 'user32.dll' name 'SetWindowLongPtrW';

const
  GWL_EXSTYLE = -20;
  WS_EX_NOACTIVATE = $08000000;

var
  GSettingsForm: TFormSettings = nil;

procedure ShowSettings(AConfig: TAppConfig; const AI18nDir: string;
  ATranslator: TTranslator);
var
  F: TFormSettings;
begin
  // Окно уже открыто: показываем его, а не создаём второе
  if GSettingsForm <> nil then
  begin
    if GSettingsForm.WindowState = wsMinimized then
      GSettingsForm.WindowState := wsNormal;
    GSettingsForm.BringToFront;
    WinSetForegroundWindow(GSettingsForm.Handle);
    Exit;
  end;

  F := TFormSettings.CreateNew(nil, 0);
  GSettingsForm := F;
  try
    F.Bind(AConfig, AI18nDir, ATranslator);
    F.ShowModal;
  finally
    GSettingsForm := nil;
    F.Free;
  end;
end;

{ TFormSettings }

constructor TFormSettings.CreateNew(AOwner: TComponent; Num: Integer);
var
  Y: Integer;
  TokenFrame: TPanel;
  TokenInner: TPanel;
  IntervalFrame: TPanel;
  IntervalInner: TPanel;
  IntervalUp: TPanel;
  IntervalDown: TPanel;
  IdleThresholdFrame: TPanel;
  IdleThresholdInner: TPanel;
  IdleThresholdUp: TPanel;
  IdleThresholdDown: TPanel;
  LangFrame: TPanel;
  LangInner: TPanel;
  LangArrow: TPanel;
  VolumeFrame: TPanel;
  VolumeInner: TPanel;
  VolumeArrow: TPanel;

  function Lbl(const ACaption: string): TLabel;
  begin
    Result := TLabel.Create(Self);
    Result.Parent := Self;
    Result.Caption := ACaption;
    Result.Font.Name := 'Inter 18pt';
    Result.Font.Size := 9;
    Result.Font.Color := THEME_TEXT_COLOR;
    Result.Left := 16;
    Result.Top := Y;
    Inc(Y, 20);
  end;

  function Chk(const ACaption: string;
    out ATextLabel: TLabel): TCheckBox;
  begin
    Result := TCheckBox.Create(Self);
    Result.Parent := Self;
    Result.Caption := '';
    Result.SetBounds(16, Y, 18, 22);

    ATextLabel := TLabel.Create(Self);
    ATextLabel.Parent := Self;
    ATextLabel.Caption := ACaption;
    ATextLabel.Font.Name := 'Inter 18pt';
    ATextLabel.Font.Size := 9;
    ATextLabel.Font.Color := THEME_TEXT_COLOR;
    ATextLabel.Transparent := True;
    ATextLabel.SetBounds(38, Y + 2, 320, 20);
    ATextLabel.FocusControl := Result;
    ATextLabel.OnClick := @CheckLabelClick;

    Inc(Y, 28);
  end;

begin
  inherited CreateNew(AOwner, Num);

  DoubleBuffered := True;
  AlphaBlend := True;
  AlphaBlendValue := 0;

  BorderStyle := bsDialog;
  Position := poScreenCenter;
  ShowInTaskBar := stAlways;
  Caption := 'Settings';
  ShowHint := True;
  Color := THEME_BG_COLOR;
  ClientWidth := 380;
  ClientHeight := 448;

  Y := 12;

  FLangLabel := Lbl('Language');
  LangFrame := TPanel.Create(Self);
  LangFrame.Parent := Self;
  LangFrame.BevelOuter := bvNone;
  LangFrame.Color := THEME_BORDER_COLOR;
  LangFrame.SetBounds(16, Y, 348, 26);

  LangInner := TPanel.Create(Self);
  LangInner.Parent := LangFrame;
  LangInner.BevelOuter := bvNone;
  LangInner.Color := THEME_BG_COLOR;
  LangInner.SetBounds(1, 1, 346, 24);
  LangInner.Cursor := crHandPoint;
  LangInner.Tag := 1;
  LangInner.OnClick := @ComboFieldClick;

  FLangValue := TLabel.Create(Self);
  FLangValue.Parent := LangInner;
  FLangValue.SetBounds(7, 3, 300, 18);
  FLangValue.Font.Name := 'Inter 18pt';
  FLangValue.Font.Size := 9;
  FLangValue.Font.Color := THEME_TEXT_COLOR;
  FLangValue.Transparent := True;
  FLangValue.Tag := 1;
  FLangValue.OnClick := @ComboFieldClick;

  LangArrow := TPanel.Create(Self);
  LangArrow.Parent := LangInner;
  LangArrow.BevelOuter := bvNone;
  LangArrow.Color := THEME_BG_COLOR;
  LangArrow.Font.Name := 'Inter 18pt';
  LangArrow.Font.Size := 9;
  LangArrow.Font.Color := THEME_TEXT_COLOR;
  LangArrow.Caption := '▼';
  LangArrow.Alignment := taCenter;
  LangArrow.Cursor := crHandPoint;
  LangArrow.Tag := 1;
  LangArrow.SetBounds(318, 0, 28, 24);
  LangArrow.OnClick := @ComboFieldClick;

  FLangCombo := TComboBox.Create(Self);
  FLangCombo.Parent := Self;
  FLangCombo.Visible := False;
  FLangCombo.Style := csDropDownList;

  Inc(Y, 32);

  FIntervalLabel := Lbl('Update interval, seconds (0 = off, 5-600)');
  IntervalFrame := TPanel.Create(Self);
  IntervalFrame.Parent := Self;
  IntervalFrame.BevelOuter := bvNone;
  IntervalFrame.Color := THEME_BORDER_COLOR;
  IntervalFrame.SetBounds(16, Y, 120, 26);

  IntervalInner := TPanel.Create(Self);
  IntervalInner.Parent := IntervalFrame;
  IntervalInner.BevelOuter := bvNone;
  IntervalInner.Color := THEME_BG_COLOR;
  IntervalInner.SetBounds(1, 1, 118, 24);

  FIntervalValue := TEdit.Create(Self);
  FIntervalValue.Parent := IntervalInner;
  FIntervalValue.SetBounds(6, 2, 78, 20);
  FIntervalValue.BorderStyle := bsNone;
  FIntervalValue.Color := THEME_BG_COLOR;
  FIntervalValue.Font.Name := 'Inter 18pt';
  FIntervalValue.Font.Size := 9;
  FIntervalValue.Font.Color := THEME_TEXT_COLOR;
  FIntervalValue.OnChange := @NumericEditChange;
  FIntervalValue.OnExit := @NumericEditExit;
  FIntervalValue.Tag := 1;

  IntervalUp := TPanel.Create(Self);
  IntervalUp.Parent := IntervalInner;
  IntervalUp.BevelOuter := bvNone;
  IntervalUp.Color := THEME_BG_COLOR;
  IntervalUp.Font.Name := 'Inter 18pt';
  IntervalUp.Font.Size := 7;
  IntervalUp.Font.Color := THEME_TEXT_COLOR;
  IntervalUp.Caption := '▲';
  IntervalUp.Alignment := taCenter;
  IntervalUp.Cursor := crHandPoint;
  IntervalUp.Tag := 11;
  IntervalUp.SetBounds(88, 1, 28, 11);
  IntervalUp.OnClick := @NumericArrowClick;

  IntervalDown := TPanel.Create(Self);
  IntervalDown.Parent := IntervalInner;
  IntervalDown.BevelOuter := bvNone;
  IntervalDown.Color := THEME_BG_COLOR;
  IntervalDown.Font.Name := 'Inter 18pt';
  IntervalDown.Font.Size := 7;
  IntervalDown.Font.Color := THEME_TEXT_COLOR;
  IntervalDown.Caption := '▼';
  IntervalDown.Alignment := taCenter;
  IntervalDown.Cursor := crHandPoint;
  IntervalDown.Tag := 12;
  IntervalDown.SetBounds(88, 12, 28, 11);
  IntervalDown.OnClick := @NumericArrowClick;

  FIntervalSpin := TSpinEdit.Create(Self);
  FIntervalSpin.Parent := Self;
  FIntervalSpin.Visible := False;
  FIntervalSpin.MinValue := 0;
  FIntervalSpin.MaxValue := 600;

  Inc(Y, 32);

  FIdleThresholdLabel := Lbl('Idle threshold, minutes');
  IdleThresholdFrame := TPanel.Create(Self);
  IdleThresholdFrame.Parent := Self;
  IdleThresholdFrame.BevelOuter := bvNone;
  IdleThresholdFrame.Color := THEME_BORDER_COLOR;
  IdleThresholdFrame.SetBounds(16, Y, 120, 26);

  IdleThresholdInner := TPanel.Create(Self);
  IdleThresholdInner.Parent := IdleThresholdFrame;
  IdleThresholdInner.BevelOuter := bvNone;
  IdleThresholdInner.Color := THEME_BG_COLOR;
  IdleThresholdInner.SetBounds(1, 1, 118, 24);

  FIdleThresholdValue := TEdit.Create(Self);
  FIdleThresholdValue.Parent := IdleThresholdInner;
  FIdleThresholdValue.SetBounds(6, 2, 78, 20);
  FIdleThresholdValue.BorderStyle := bsNone;
  FIdleThresholdValue.Color := THEME_BG_COLOR;
  FIdleThresholdValue.Font.Name := 'Inter 18pt';
  FIdleThresholdValue.Font.Size := 9;
  FIdleThresholdValue.Font.Color := THEME_TEXT_COLOR;
  FIdleThresholdValue.OnChange := @NumericEditChange;
  FIdleThresholdValue.OnExit := @NumericEditExit;
  FIdleThresholdValue.Tag := 2;

  IdleThresholdUp := TPanel.Create(Self);
  IdleThresholdUp.Parent := IdleThresholdInner;
  IdleThresholdUp.BevelOuter := bvNone;
  IdleThresholdUp.Color := THEME_BG_COLOR;
  IdleThresholdUp.Font.Name := 'Inter 18pt';
  IdleThresholdUp.Font.Size := 7;
  IdleThresholdUp.Font.Color := THEME_TEXT_COLOR;
  IdleThresholdUp.Caption := '▲';
  IdleThresholdUp.Alignment := taCenter;
  IdleThresholdUp.Cursor := crHandPoint;
  IdleThresholdUp.Tag := 21;
  IdleThresholdUp.SetBounds(88, 1, 28, 11);
  IdleThresholdUp.OnClick := @NumericArrowClick;

  IdleThresholdDown := TPanel.Create(Self);
  IdleThresholdDown.Parent := IdleThresholdInner;
  IdleThresholdDown.BevelOuter := bvNone;
  IdleThresholdDown.Color := THEME_BG_COLOR;
  IdleThresholdDown.Font.Name := 'Inter 18pt';
  IdleThresholdDown.Font.Size := 7;
  IdleThresholdDown.Font.Color := THEME_TEXT_COLOR;
  IdleThresholdDown.Caption := '▼';
  IdleThresholdDown.Alignment := taCenter;
  IdleThresholdDown.Cursor := crHandPoint;
  IdleThresholdDown.Tag := 22;
  IdleThresholdDown.SetBounds(88, 12, 28, 11);
  IdleThresholdDown.OnClick := @NumericArrowClick;

  FIdleThresholdSpin := TSpinEdit.Create(Self);
  FIdleThresholdSpin.Parent := Self;
  FIdleThresholdSpin.Visible := False;
  FIdleThresholdSpin.MinValue := 0;
  FIdleThresholdSpin.MaxValue := 120;

  Inc(Y, 32);

  FTokenLabel := Lbl('IPinfo token');

  FTokenLinkLabel := TLabel.Create(Self);
  FTokenLinkLabel.Parent := Self;
  FTokenLinkLabel.ShowHint := True;
  FTokenLinkLabel.Font.Name := 'Inter 18pt';
  FTokenLinkLabel.Font.Size := 9;
  FTokenLinkLabel.Font.Color := THEME_LINK_COLOR;
  FTokenLinkLabel.Font.Style := [fsUnderline];
  FTokenLinkLabel.Transparent := True;
  FTokenLinkLabel.Cursor := crHandPoint;
  FTokenLinkLabel.OnClick := @TokenLinkClick;

  TokenFrame := TPanel.Create(Self);
  TokenFrame.Parent := Self;
  TokenFrame.BevelOuter := bvNone;
  TokenFrame.Color := THEME_BORDER_COLOR;
  TokenFrame.SetBounds(16, Y, 348, 26);

  TokenInner := TPanel.Create(Self);
  TokenInner.Parent := TokenFrame;
  TokenInner.BevelOuter := bvNone;
  TokenInner.Color := THEME_BG_COLOR;
  TokenInner.SetBounds(1, 1, 346, 24);

  FTokenEdit := TEdit.Create(Self);
  FTokenEdit.Parent := TokenInner;
  FTokenEdit.AutoSize := False;
  FTokenEdit.BorderStyle := bsNone;
  FTokenEdit.ParentColor := False;
  FTokenEdit.ParentFont := False;
  FTokenEdit.Color := THEME_BG_COLOR;
  FTokenEdit.Font.Name := 'Inter 18pt';
  FTokenEdit.Font.Size := 9;
  FTokenEdit.Font.Color := THEME_TEXT_COLOR;
  FTokenEdit.SetBounds(6, 3, 300, 18);
  FTokenEdit.PasswordChar := '*';

  FTokenToggle := TImage.Create(Self);
  FTokenToggle.Parent := TokenInner;
  FTokenToggle.SetBounds(316, 0, 24, 24);
  FTokenToggle.Center := True;
  FTokenToggle.Transparent := True;
  FTokenToggle.Cursor := crHandPoint;
  FTokenToggle.OnClick := @TokenToggleClick;

  UpdateTokenToggleIcon;

  Inc(Y, 32);

  FVolumeLabel := Lbl('Sound volume');
  VolumeFrame := TPanel.Create(Self);
  VolumeFrame.Parent := Self;
  VolumeFrame.BevelOuter := bvNone;
  VolumeFrame.Color := THEME_BORDER_COLOR;
  VolumeFrame.SetBounds(16, Y, 160, 26);

  VolumeInner := TPanel.Create(Self);
  VolumeInner.Parent := VolumeFrame;
  VolumeInner.BevelOuter := bvNone;
  VolumeInner.Color := THEME_BG_COLOR;
  VolumeInner.SetBounds(1, 1, 158, 24);
  VolumeInner.Cursor := crHandPoint;
  VolumeInner.Tag := 2;
  VolumeInner.OnClick := @ComboFieldClick;

  FVolumeValue := TLabel.Create(Self);
  FVolumeValue.Parent := VolumeInner;
  FVolumeValue.SetBounds(7, 3, 110, 18);
  FVolumeValue.Font.Name := 'Inter 18pt';
  FVolumeValue.Font.Size := 9;
  FVolumeValue.Font.Color := THEME_TEXT_COLOR;
  FVolumeValue.Transparent := True;
  FVolumeValue.Tag := 2;
  FVolumeValue.OnClick := @ComboFieldClick;

  VolumeArrow := TPanel.Create(Self);
  VolumeArrow.Parent := VolumeInner;
  VolumeArrow.BevelOuter := bvNone;
  VolumeArrow.Color := THEME_BG_COLOR;
  VolumeArrow.Font.Name := 'Inter 18pt';
  VolumeArrow.Font.Size := 9;
  VolumeArrow.Font.Color := THEME_TEXT_COLOR;
  VolumeArrow.Caption := '▼';
  VolumeArrow.Alignment := taCenter;
  VolumeArrow.Cursor := crHandPoint;
  VolumeArrow.Tag := 2;
  VolumeArrow.SetBounds(130, 0, 28, 24);
  VolumeArrow.OnClick := @ComboFieldClick;

  FVolumeCombo := TComboBox.Create(Self);
  FVolumeCombo.Parent := Self;
  FVolumeCombo.Visible := False;
  FVolumeCombo.Style := csDropDownList;

  Inc(Y, 32);

  FNotifyCheck := Chk('Show balloon notification', FNotifyCheckLabel);
  FAutoCheck := Chk('Start with Windows', FAutoCheckLabel);
  FPortableCheck := Chk('Portable Mode', FPortableCheckLabel);

  FLogCheck := Chk('Enable logging', FLogCheckLabel);

  // Log file link on the same row.
  FLogFileLabel := TLabel.Create(Self);
  FLogFileLabel.Parent := Self;
  FLogFileLabel.Caption := 'RidbowtTrayFlag.log';
  FLogFileLabel.Font.Name := 'Inter 18pt';
  FLogFileLabel.Font.Size := 9;
  FLogFileLabel.Font.Color := THEME_LINK_COLOR;
  FLogFileLabel.Font.Style := [fsUnderline];
  FLogFileLabel.Transparent := True;
  FLogFileLabel.Cursor := crHandPoint;
  FLogFileLabel.SetBounds(0, FLogCheckLabel.Top, 174, 20);
  FLogFileLabel.Alignment := taLeftJustify;
  FLogFileLabel.OnClick := @LogFileClick;

  FNoteLabel := Lbl('Changes apply immediately');
  FNoteLabel.Top := FLogCheckLabel.Top + 24;
  FNoteLabel.Font.Color := THEME_DISABLED_TEXT;

  FOkButton := CreateDarkButton(Self, 'OK', @OkClick,
    ClientWidth - 2 * 90 - 24, ClientHeight - 40, 90, BTN_OK_BG);

  FCancelButton := CreateDarkButton(Self, 'Cancel', @CancelClick,
    ClientWidth - 90 - 16, ClientHeight - 40, 90, BTN_CANCEL_BG);

  // Watches mouse clicks while a dropdown list is open (see PopupTimerTick).
  FPopupTimer := TTimer.Create(Self);
  FPopupTimer.Enabled := False;
  FPopupTimer.Interval := 30;
  FPopupTimer.OnTimer := @PopupTimerTick;
end;

procedure TFormSettings.DoShow;
begin
  inherited DoShow;

  Application.QueueAsyncCall(@MakeVisibleAfterPaint, 0);
end;

procedure TFormSettings.MakeVisibleAfterPaint(Data: PtrInt);
begin
  Update;
  AlphaBlendValue := 255;
end;

procedure TFormSettings.LogFileClick(Sender: TObject);
var
  DataDir: string;
  LogPath: string;
begin
  DataDir := GetDataDirectory;
  LogPath := IncludeTrailingPathDelimiter(DataDir) +
    'RidbowtTrayFlag.log';

  if FileExists(LogPath) then
    ExecuteProcess('explorer.exe', '/select,"' + LogPath + '"')
  else
    ExecuteProcess('explorer.exe', '"' + DataDir + '"');
end;

procedure TFormSettings.TokenLinkClick(Sender: TObject);
begin
  OpenURL(URL_IPINFO_DASHBOARD);
end;

procedure TFormSettings.ComboFieldClick(Sender: TObject);
var
  Display: TControl;
  P: TPoint;
  PopupHeight: Integer;
  ClickedTarget: TComboBox;
begin
  if not (Sender is TControl) then
    Exit;

  if TControl(Sender).Tag = 1 then
    ClickedTarget := FLangCombo
  else if TControl(Sender).Tag = 2 then
    ClickedTarget := FVolumeCombo
  else
    Exit;

  // The list is open: hide it. A second click on the same field only
  // closes it; a click on the other field closes it and opens that one.
  if (FPopupForm <> nil) and FPopupForm.Visible then
  begin
    ClosePopup;
    if FPopupTarget = ClickedTarget then
    begin
      FPopupTarget := nil;
      Exit;
    end;
  end;

  FPopupTarget := ClickedTarget;

  if ClickedTarget = FLangCombo then
    Display := FLangValue.Parent
  else
    Display := FVolumeValue.Parent;

  PopupHeight := FPopupTarget.Items.Count * 24;
  if PopupHeight > 180 then
    PopupHeight := 180;

  if PopupHeight < 24 then
    PopupHeight := 24;

  // The list is a child panel of this form, not a separate window, so the
  // settings window stays active (its title bar does not turn gray).
  // Created once, then only shown and hidden.
  if FPopupForm = nil then
  begin
    FPopupForm := TPanel.Create(Self);
    FPopupForm.Parent := Self;
    FPopupForm.BevelOuter := bvNone;
    FPopupForm.Color := THEME_BORDER_COLOR;
    FPopupForm.Visible := False;

    FPopupList := TListBox.Create(FPopupForm);
    FPopupList.Parent := FPopupForm;
    FPopupList.BorderStyle := bsNone;
    FPopupList.Style := lbOwnerDrawFixed;
    FPopupList.ItemHeight := 24;
    FPopupList.Color := THEME_BG_COLOR;
    FPopupList.Font.Name := 'Inter 18pt Medium';
    FPopupList.Font.Size := 9;
    FPopupList.Font.Color := THEME_TEXT_COLOR;
    FPopupList.OnDrawItem := @PopupDrawItem;
    FPopupList.OnClick := @PopupItemClick;
    FPopupList.OnMouseMove := @PopupMouseMove;
    FPopupList.OnMouseLeave := @PopupMouseLeave;
  end;

  // Position in the client coordinates of this form, right under the field.
  P := ScreenToClient(Display.ClientToScreen(Types.Point(0, Display.Height)));
  FPopupForm.SetBounds(P.X, P.Y, Display.Width, PopupHeight + 2);
  FPopupList.SetBounds(1, 1, Display.Width - 2, PopupHeight);

  FPopupList.Items.Assign(FPopupTarget.Items);
  FPopupList.ItemIndex := FPopupTarget.ItemIndex;
  FHotIndex := FPopupList.ItemIndex;

  FPopupForm.Visible := True;
  FPopupForm.BringToFront;
  FPopupList.SetFocus;

  FPopupDisplay := Display;
  FPopupTimer.Enabled := True;
end;

procedure TFormSettings.PopupDrawItem(Control: TWinControl;
  Index: Integer; ARect: TRect; State: TOwnerDrawState);
var
  ItemText: string;
  TextY: Integer;
begin
  if not (Control is TListBox) then
    Exit;

  if (Index < 0) or (Index >= TListBox(Control).Items.Count) then
    Exit;

  ItemText := TListBox(Control).Items[Index];

  with TListBox(Control).Canvas do
  begin
    Brush.Style := bsSolid;

    if Index = FHotIndex then
      Brush.Color := THEME_SELECTION_COLOR
    else
      Brush.Color := THEME_BG_COLOR;

    FillRect(ARect);

    Font.Assign(TListBox(Control).Font);
    Font.Color := THEME_TEXT_COLOR;

    TextY := ARect.Top +
      ((ARect.Bottom - ARect.Top) - TextHeight(ItemText)) div 2;

    TextOut(ARect.Left + 8, TextY, ItemText);
  end;
end;

procedure TFormSettings.PopupMouseMove(Sender: TObject;
  Shift: TShiftState; X, Y: Integer);
var
  NewIndex: Integer;
begin
  if not (Sender is TListBox) then
    Exit;

  NewIndex := TListBox(Sender).ItemAtPos(Types.Point(X, Y), True);

  if NewIndex <> FHotIndex then
  begin
    FHotIndex := NewIndex;
    TListBox(Sender).Invalidate;
  end;
end;

procedure TFormSettings.PopupMouseLeave(Sender: TObject);
begin
  FHotIndex := -1;

  if FPopupList <> nil then
    FPopupList.Invalidate;
end;

// Hides the list. Focus is moved to the OK button BEFORE hiding: if the
// focused list disappears first, Windows gives the focus to the first edit
// field in tab order (update interval) and selects its text.
procedure TFormSettings.ClosePopup;
begin
  FPopupTimer.Enabled := False;

  // Move focus to OK only if the list itself still has it. If the user
  // clicked another field, that field already has focus and must keep it.
  if (FPopupList <> nil) and (ActiveControl = FPopupList) and
     FOkButton.CanFocus then
    ActiveControl := FOkButton;

  if FPopupForm <> nil then
    FPopupForm.Visible := False;
end;

// While a list is open: a left click outside the list and outside the field
// that opened it closes the list. A click on that field is left to
// ComboFieldClick, so it can still toggle the list.
procedure TFormSettings.PopupTimerTick(Sender: TObject);
var
  P, Org: TPoint;
  R: TRect;
begin
  if (FPopupForm = nil) or (not FPopupForm.Visible) then
  begin
    FPopupTimer.Enabled := False;
    Exit;
  end;

  if (WinGetAsyncKeyState(VK_LBUTTON) and $8000) = 0 then
    Exit;

  P := Mouse.CursorPos;

  Org := FPopupForm.ClientToScreen(Types.Point(0, 0));
  R := Types.Rect(Org.X, Org.Y, Org.X + FPopupForm.Width,
    Org.Y + FPopupForm.Height);
  if Types.PtInRect(R, P) then
    Exit;

  if FPopupDisplay <> nil then
  begin
    Org := FPopupDisplay.ClientToScreen(Types.Point(0, 0));
    R := Types.Rect(Org.X, Org.Y, Org.X + FPopupDisplay.Width,
      Org.Y + FPopupDisplay.Height);
    if Types.PtInRect(R, P) then
      Exit;
  end;

  ClosePopup;
  FPopupTarget := nil;
end;

procedure TFormSettings.PopupItemClick(Sender: TObject);
begin
  if (FPopupTarget <> nil) and
     (FPopupList <> nil) and
     (FPopupList.ItemIndex >= 0) then
  begin
    FPopupTarget.ItemIndex := FPopupList.ItemIndex;

    if FPopupTarget = FLangCombo then
      FLangValue.Caption := FPopupTarget.Text
    else if FPopupTarget = FVolumeCombo then
      FVolumeValue.Caption := FPopupTarget.Text;
  end;

  // Only hide: the panel is reused, never freed inside its own handler.
  ClosePopup;
  FPopupTarget := nil;
end;

procedure TFormSettings.PopupDeactivate(Sender: TObject);
begin
  if FPopupForm <> nil then
    FPopupForm.Hide;
end;


procedure TFormSettings.NumericEditChange(Sender: TObject);
var
  SpinControl: TSpinEdit;
  Number: Integer;
begin
  SpinControl := nil;

  case TEdit(Sender).Tag of
    1: SpinControl := FIntervalSpin;
    2: SpinControl := FIdleThresholdSpin;
  end;

  if (SpinControl <> nil) and
     TryStrToInt(TEdit(Sender).Text, Number) then
  begin
    if Number < SpinControl.MinValue then
      Number := SpinControl.MinValue;

    if Number > SpinControl.MaxValue then
      Number := SpinControl.MaxValue;

    if (TEdit(Sender).Tag = 1) and (Number > 0) and (Number < 5) then
      Number := 5;

    SpinControl.Value := Number;
  end;
end;

procedure TFormSettings.NumericEditExit(Sender: TObject);
var
  SpinControl: TSpinEdit;
  EditControl: TEdit;
  Number: Integer;
begin
  EditControl := TEdit(Sender);
  SpinControl := nil;

  case EditControl.Tag of
    1: SpinControl := FIntervalSpin;
    2: SpinControl := FIdleThresholdSpin;
  end;

  if SpinControl = nil then
    Exit;

  if not TryStrToInt(EditControl.Text, Number) then
    Number := SpinControl.Value;

  if Number < SpinControl.MinValue then
    Number := SpinControl.MinValue;

  if Number > SpinControl.MaxValue then
    Number := SpinControl.MaxValue;

  // The update interval allows only 0 (off) or 5-600 seconds.
  if (EditControl.Tag = 1) and (Number > 0) and (Number < 5) then
    Number := 5;

  SpinControl.Value := Number;
  EditControl.Text := IntToStr(Number);
end;

procedure TFormSettings.NumericArrowClick(Sender: TObject);
var
  SpinControl: TSpinEdit;
  EditControl: TEdit;
  ArrowTag: Integer;
begin
  if not (Sender is TPanel) then
    Exit;

  ArrowTag := TPanel(Sender).Tag;
  SpinControl := nil;
  EditControl := nil;

  case ArrowTag div 10 of
    1:
      begin
        SpinControl := FIntervalSpin;
        EditControl := FIntervalValue;
      end;
    2:
      begin
        SpinControl := FIdleThresholdSpin;
        EditControl := FIdleThresholdValue;
      end;
  end;

  if (SpinControl = nil) or (EditControl = nil) then
    Exit;

  case ArrowTag mod 10 of
    1:
      begin
        if SpinControl.Value < SpinControl.MaxValue then
        begin
          if (EditControl.Tag = 1) and (SpinControl.Value = 0) then
            SpinControl.Value := 5
          else
            SpinControl.Value := SpinControl.Value + 1;
        end;
      end;

    2:
      begin
        if SpinControl.Value > SpinControl.MinValue then
        begin
          if (EditControl.Tag = 1) and (SpinControl.Value <= 5) then
            SpinControl.Value := 0
          else
            SpinControl.Value := SpinControl.Value - 1;
        end;
      end;
  else
    Exit;
  end;

  EditControl.Text := IntToStr(SpinControl.Value);
end;

procedure TFormSettings.CheckLabelClick(Sender: TObject);
var
  CheckBox: TCheckBox;
begin
  if not (Sender is TLabel) then
    Exit;

  CheckBox := TCheckBox(TLabel(Sender).FocusControl);

  if CheckBox <> nil then
    CheckBox.Checked := not CheckBox.Checked;
end;

procedure TFormSettings.PopulateLanguages;
var
  Files: TStringList;
  I: Integer;
  Code: string;
  ResourceDir: string;
begin
  FLangCombo.Items.Clear;

  ResourceDir := ExtractFileName(
    ExcludeTrailingPathDelimiter(FI18nDir)
  );

  Files := TStringList.Create;
  try
    ListResources(ResourceDir, '.json', Files);

    for I := 0 to Files.Count - 1 do
    begin
      Code := ChangeFileExt(ExtractFileName(Files[I]), '');

      if (Code <> '') and (FLangCombo.Items.IndexOf(Code) < 0) then
        FLangCombo.Items.Add(Code);
    end;
  finally
    Files.Free;
  end;

  if FLangCombo.Items.Count = 0 then
    FLangCombo.Items.Add('en');
end;

procedure TFormSettings.SetHintForControlTree(AControl: TControl;
  const AHint: string);
var
  I: Integer;
begin
  if AControl = nil then
    Exit;

  AControl.Hint := AHint;
  AControl.ShowHint := AHint <> '';

  if AControl is TWinControl then
    for I := 0 to TWinControl(AControl).ControlCount - 1 do
      SetHintForControlTree(TWinControl(AControl).Controls[I], AHint);
end;

procedure TFormSettings.Bind(AConfig: TAppConfig; const AI18nDir: string;
  ATranslator: TTranslator);
var
  Idx: Integer;
begin
  FConfig := AConfig;
  FTranslator := ATranslator;
  FI18nDir := AI18nDir;

  PopulateLanguages;

  Idx := FLangCombo.Items.IndexOf(FTranslator.CurrentLang);
  if Idx < 0 then
    Idx := FLangCombo.Items.IndexOf('en');
  if Idx < 0 then
    Idx := 0;
  FLangCombo.ItemIndex := Idx;
  FLangValue.Caption := FLangCombo.Text;

  FIntervalSpin.Value := FConfig.UpdateInterval;
  FIntervalValue.Text := IntToStr(FIntervalSpin.Value);

  FIdleThresholdSpin.Value := FConfig.IdleThresholdMins;
  FIdleThresholdValue.Text := IntToStr(FIdleThresholdSpin.Value);

  FTokenEdit.Text := FConfig.IpInfoToken;

  FNotifyCheck.Checked := FConfig.Notifications;
  FAutoCheck.Checked := AutostartEnabled;
  FPortableCheck.Checked := FConfig.PortableMode;
  FLogCheck.Checked := FConfig.LogEnabled;

  FVolumeCombo.Items.Clear;
  FVolumeCombo.Items.Add(FTranslator.Get('settings_volume_off'));
  FVolumeCombo.Items.Add(FTranslator.Get('settings_volume_low'));
  FVolumeCombo.Items.Add(FTranslator.Get('settings_volume_medium'));
  FVolumeCombo.Items.Add(FTranslator.Get('settings_volume_high'));

  if FConfig.VolumeLevel = '0' then
    FVolumeCombo.ItemIndex := 0
  else if FConfig.VolumeLevel = 'low' then
    FVolumeCombo.ItemIndex := 1
  else if FConfig.VolumeLevel = 'high' then
    FVolumeCombo.ItemIndex := 3
  else
    FVolumeCombo.ItemIndex := 2;

  FVolumeValue.Caption := FVolumeCombo.Text;

  Caption := StripEmoji(FTranslator.Get('settings_title'));
  SetLabelEmoji(FLangLabel, FTranslator.Get('settings_language'));
  SetLabelEmoji(FIntervalLabel, FTranslator.Get('settings_interval'));
  SetLabelEmoji(FIdleThresholdLabel, FTranslator.Get('settings_idle_threshold'));
  SetLabelEmoji(FTokenLabel, FTranslator.Get('settings_token'));

  FTokenLinkLabel.Caption := FTranslator.Get('settings_token_link');
  FTokenLinkLabel.Hint := FTranslator.Get('settings_token_link_hint');

  FTokenLabel.Canvas.Font.Assign(FTokenLabel.Font);
  FTokenLinkLabel.Left :=
    FTokenLabel.Left + FTokenLabel.Canvas.TextWidth(FTokenLabel.Caption) + 10;
  FTokenLinkLabel.Top := FTokenLabel.Top;

  SetLabelEmoji(FVolumeLabel, FTranslator.Get('settings_volume'));
  SetLabelEmoji(FNotifyCheckLabel, FTranslator.Get('settings_notifications'));
  SetLabelEmoji(FAutoCheckLabel, FTranslator.Get('settings_autostart'));
  SetLabelEmoji(FPortableCheckLabel, FTranslator.Get('settings_portable'));

  SetLabelEmoji(FLogCheckLabel, FTranslator.Get('settings_logging'));
  FLogCheckLabel.Canvas.Font.Assign(FLogCheckLabel.Font);
  FLogFileLabel.Left :=
    FLogCheckLabel.Left +
    FLogCheckLabel.Canvas.TextWidth(FLogCheckLabel.Caption) + 18;
  FLogFileLabel.Top := FLogCheckLabel.Top;
  FLogCheck.Hint := FTranslator.Get('settings_logging_hint');
  FLogCheck.ShowHint := True;
  FLogCheckLabel.Hint := FLogCheck.Hint;
  FLogCheckLabel.ShowHint := True;

  FLogFileLabel.Hint := FTranslator.Get('settings_log_file_hint');
  FLogFileLabel.ShowHint := True;
  FNoteLabel.Caption := FTranslator.Get('settings_apply_note');
  SetPanelEmoji(FOkButton, FTranslator.Get('btn_ok'));
  SetPanelEmoji(FCancelButton, FTranslator.Get('btn_cancel'));

  // Localized tooltips
  SetHintForControlTree(FLangValue.Parent.Parent,
    FTranslator.Get('settings_language_hint'));

  SetHintForControlTree(FIntervalValue.Parent.Parent,
    FTranslator.Get('settings_interval_hint'));

  SetHintForControlTree(FIdleThresholdValue.Parent.Parent,
    FTranslator.Get('settings_idle_threshold_hint'));

  FTokenEdit.Hint := FTranslator.Get('settings_token_hint');
  FTokenEdit.ShowHint := True;

  SetHintForControlTree(FVolumeValue.Parent.Parent,
    FTranslator.Get('settings_volume_hint'));

  FNotifyCheck.Hint := FTranslator.Get('settings_notifications_hint');
  FNotifyCheck.ShowHint := True;
  FNotifyCheckLabel.Hint := FNotifyCheck.Hint;
  FNotifyCheckLabel.ShowHint := True;

  FAutoCheck.Hint := FTranslator.Get('settings_autostart_hint');
  FAutoCheck.ShowHint := True;
  FAutoCheckLabel.Hint := FAutoCheck.Hint;
  FAutoCheckLabel.ShowHint := True;

  FPortableCheck.Hint := FTranslator.Get('settings_portable_hint');
  FPortableCheck.ShowHint := True;
  FPortableCheckLabel.Hint := FPortableCheck.Hint;
  FPortableCheckLabel.ShowHint := True;

  // При открытии окна не ставим курсор в поле ввода
  FOkButton.TabStop := True;
  ActiveControl := FOkButton;
end;

procedure TFormSettings.OkClick(Sender: TObject);
var
  UserDeclined: Boolean;
begin
  if FConfig = nil then
  begin
    Close;
    Exit;
  end;

  // Switch storage before saving the remaining settings.
  if FPortableCheck.Checked <> FConfig.PortableMode then
  begin
    if not FConfig.SetPortableMode(
      FPortableCheck.Checked,
      UserDeclined,
      FTranslator.Get('settings_portable_overwrite_title'),
      FTranslator.Get('settings_portable_overwrite_message'),
      FTranslator.Get('settings_portable_overwrite_yes'),
      FTranslator.Get('settings_portable_overwrite_no'),
      FTranslator.Get('settings_portable_overwrite_cancel')) then
    begin
      FPortableCheck.Checked := FConfig.PortableMode;

      if not UserDeclined then
        MessageDlg(
          FTranslator.Get('settings_portable_error'),
          mtError, [mbOK], 0);

      Exit;
    end;
  end;

  if FLangCombo.ItemIndex >= 0 then
    FConfig.Language := FLangCombo.Items[FLangCombo.ItemIndex];

  if (FIntervalSpin.Value > 0) and (FIntervalSpin.Value < 5) then
    FIntervalSpin.Value := 5;

  FIntervalValue.Text := IntToStr(FIntervalSpin.Value);
  FConfig.UpdateInterval := FIntervalSpin.Value;
  FConfig.IdleThresholdMins := FIdleThresholdSpin.Value;
  FConfig.IpInfoToken := Trim(FTokenEdit.Text);

  FConfig.Notifications := FNotifyCheck.Checked;
  FConfig.LogEnabled := FLogCheck.Checked;
  FConfig.Autostart := FAutoCheck.Checked;
  SetAutostart(FAutoCheck.Checked);

  case FVolumeCombo.ItemIndex of
    0: FConfig.VolumeLevel := '0';
    1: FConfig.VolumeLevel := 'low';
    3: FConfig.VolumeLevel := 'high';
  else
    FConfig.VolumeLevel := 'medium';
  end;

  FConfig.SaveSettings;
  Close;
end;

procedure TFormSettings.UpdateTokenToggleIcon;
var
  EmojiGraphic: TGraphic;
begin
  if FTokenEdit.PasswordChar = #0 then
    EmojiGraphic := GetEmojiIcon('1f441', 24)
  else
    EmojiGraphic := GetEmojiIcon('1f648', 20);

  if EmojiGraphic <> nil then
    FTokenToggle.Picture.Assign(EmojiGraphic);
end;

procedure TFormSettings.TokenToggleClick(Sender: TObject);
begin
  if FTokenEdit.PasswordChar = #0 then
    FTokenEdit.PasswordChar := '*'
  else
    FTokenEdit.PasswordChar := #0;

  UpdateTokenToggleIcon;
end;

procedure TFormSettings.CancelClick(Sender: TObject);
begin
  Close;
end;

end.