unit Ridbowt.TrayMenu;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Types, LCLType, LCLIntf,
  ExtCtrls;

type
  TMenuItemData = record
    Caption: string;
    Enabled: Boolean;
    IsSeparator: Boolean;
    OnClick: TNotifyEvent;
  end;

  TFormTrayMenu = class(TForm)
  private
    FItems: array of TMenuItemData;
    FHoverIndex: Integer;
    FPressedIndex: Integer;
    FCloseTimer: TTimer;
    FOutsideHideTick: QWord;
    FItemHeight: Integer;
    FItemPadding: Integer;
    FSeparatorHeight: Integer;

    function GetItemRect(Index: Integer): TRect;
    function GetItemAtPos(X, Y: Integer): Integer;
    function GetItemContentWidth(Index: Integer): Integer;
    procedure CloseTimerTick(Sender: TObject);
    procedure FormHide(Sender: TObject);
    procedure UpdateHeight;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure AddItem(const ACaption: string; AEnabled: Boolean = True;
      AOnClick: TNotifyEvent = nil);
    procedure AddSeparator;
    procedure SetItemClick(Index: Integer; AHandler: TNotifyEvent);
    procedure SetItemCaption(Index: Integer; const ACaption: string);
    procedure BuildMenu;
    procedure ShowMenu(X, Y: Integer);
  published
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormPaint(Sender: TObject);
    procedure FormMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure FormMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure FormMouseMove(Sender: TObject; Shift: TShiftState;
      X, Y: Integer);
    procedure FormDeactivate(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word;
      Shift: TShiftState);
  end;

var
  FormTrayMenu: TFormTrayMenu;

implementation

uses
  Ridbowt.Themes, Ridbowt.Emoji, Clipbrd;

{$R *.lfm}

function GetAsyncKeyState(vKey: LongInt): SmallInt; stdcall;
  external 'user32.dll' name 'GetAsyncKeyState';


function WinSetWindowPos(hWnd, hWndInsertAfter: PtrUInt;
  X, Y, cx, cy: LongInt; uFlags: LongWord): LongBool; stdcall;
  external 'user32.dll' name 'SetWindowPos';

function WinSetForegroundWindow(hWnd: PtrUInt): LongBool; stdcall;
  external 'user32.dll' name 'SetForegroundWindow';

function WinEnableWindow(hWnd: PtrUInt; bEnable: LongBool): LongBool; stdcall;
  external 'user32.dll' name 'EnableWindow';

// Один источник масштаба для всего меню: DPI экрана.
// Тот же, по которому масштабируются шрифт и иконки.
function ScaleDpi(AValue: Integer): Integer;
begin
  Result := (AValue * Screen.PixelsPerInch + 48) div 96;
end;

{ TFormTrayMenu }

constructor TFormTrayMenu.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);

  BorderStyle := bsNone;
  FormStyle := fsStayOnTop;
  
  Position := poDesigned;
  DoubleBuffered := True;
  KeyPreview := True;
  Color := THEME_BG_COLOR;

  ClientWidth := 240;
  ClientHeight := 1;

  FItemHeight := ScaleDpi(28);
  FItemPadding := 8;
  FSeparatorHeight := ScaleDpi(9);
  FHoverIndex := -1;
  SetLength(FItems, 0);

  OnPaint := @FormPaint;
  FPressedIndex := -1;
  OnMouseDown := @FormMouseDown;
  OnMouseUp := @FormMouseUp;
  OnMouseMove := @FormMouseMove;
  OnDeactivate := @FormDeactivate;
  OnHide := @FormHide;

  FOutsideHideTick := 0;
  FCloseTimer := TTimer.Create(Self);
  FCloseTimer.Enabled := False;
  FCloseTimer.Interval := 30;
  FCloseTimer.OnTimer := @CloseTimerTick;
  OnKeyDown := @FormKeyDown;
end;

destructor TFormTrayMenu.Destroy;
begin
  SetLength(FItems, 0);
  inherited Destroy;
end;

procedure TFormTrayMenu.FormCreate(Sender: TObject);
begin
  BorderStyle := bsNone;
  FormStyle := fsStayOnTop;
  
  Position := poDesigned;
  DoubleBuffered := True;
  KeyPreview := True;
  Color := THEME_BG_COLOR;

  ClientWidth := 240;
  ClientHeight := 1;

  FItemHeight := ScaleDpi(28);
  FItemPadding := 8;
  FSeparatorHeight := ScaleDpi(9);
  FHoverIndex := -1;
  SetLength(FItems, 0);
end;

procedure TFormTrayMenu.FormDestroy(Sender: TObject);
begin
  SetLength(FItems, 0);
end;

procedure TFormTrayMenu.AddItem(const ACaption: string; AEnabled: Boolean;
  AOnClick: TNotifyEvent);
var
  Item: TMenuItemData;
begin
  Item.Caption := ACaption;
  Item.Enabled := AEnabled;
  Item.IsSeparator := False;
  Item.OnClick := AOnClick;

  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := Item;
end;

procedure TFormTrayMenu.AddSeparator;
var
  Item: TMenuItemData;
begin
  Item.Caption := '-';
  Item.Enabled := True;
  Item.IsSeparator := True;
  Item.OnClick := nil;

  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := Item;
end;

procedure TFormTrayMenu.SetItemClick(Index: Integer; AHandler: TNotifyEvent);
begin
  if (Index >= 0) and (Index <= High(FItems)) and (not FItems[Index].IsSeparator) then
    FItems[Index].OnClick := AHandler;
end;

procedure TFormTrayMenu.SetItemCaption(Index: Integer; const ACaption: string);
begin
  if (Index < 0) or (Index > High(FItems)) then
    Exit;

  if FItems[Index].IsSeparator then
    Exit;

  // No repaint when the text did not change.
  if FItems[Index].Caption = ACaption then
    Exit;

  FItems[Index].Caption := ACaption;

  if Visible then
    Invalidate;
end;

function TFormTrayMenu.GetItemRect(Index: Integer): TRect;
var
  I, Y, TopPadding: Integer;
const
  LeftPadding = 8;
  RightPadding = 8;
begin
  TopPadding := ScaleDpi(6);
  Y := TopPadding;

  for I := 0 to Index - 1 do
  begin
    if FItems[I].IsSeparator then
      Inc(Y, FSeparatorHeight)
    else
      Inc(Y, FItemHeight);
  end;

  Result := Rect(LeftPadding, Y, ClientWidth - RightPadding, Y + FItemHeight);

  if FItems[Index].IsSeparator then
    Result.Bottom := Y + FSeparatorHeight;
    
  // Защита от выхода за нижнюю границу (с учетом отступа)
  if Result.Bottom > ClientHeight - ScaleDpi(6) then
    Result.Bottom := ClientHeight - ScaleDpi(6);
end;

function TFormTrayMenu.GetItemAtPos(X, Y: Integer): Integer;
var
  I: Integer;
  ItemRect: TRect;
begin
  Result := -1;

  for I := 0 to High(FItems) do
  begin
    ItemRect := GetItemRect(I);

    if (Y >= ItemRect.Top) and (Y < ItemRect.Bottom) then
    begin
      if not FItems[I].IsSeparator then
        Result := I;
      Exit;
    end;
  end;
end;

function TFormTrayMenu.GetItemContentWidth(Index: Integer): Integer;
var
  Key, Txt: string;
  EmojiImg: TGraphic;
begin
  SplitEmoji(FItems[Index].Caption, Key, Txt);
  EmojiImg := nil;
  if Key <> '' then
    EmojiImg := GetEmojiIcon(Key, EmojiIconSize);

  if EmojiImg <> nil then
    Result := EmojiImg.Width + 6 + Canvas.TextWidth(Txt)
  else
    Result := Canvas.TextWidth(FItems[Index].Caption);
end;

procedure TFormTrayMenu.UpdateHeight;
var
  I, TotalHeight, TopPadding, BottomPadding: Integer;
begin
  TopPadding := ScaleDpi(6);
  BottomPadding := ScaleDpi(6);

  TotalHeight := TopPadding;

  for I := 0 to High(FItems) do
  begin
    if FItems[I].IsSeparator then
      Inc(TotalHeight, FSeparatorHeight)
    else
      Inc(TotalHeight, FItemHeight);
  end;

  TotalHeight := TotalHeight + BottomPadding;
  ClientHeight := TotalHeight;
end;

procedure TFormTrayMenu.BuildMenu;
begin
  SetLength(FItems, 0);

  AddItem('IP: loading...', True);
  AddItem('City: loading...', True);
  AddItem('Provider: loading...', True);

  AddSeparator;

  AddItem('Update IP Now');

  AddSeparator;

  AddItem('Speedtest (in browser)');
  AddItem('Check for DNS Leaks');
  AddItem('Details in Browser');

  AddSeparator;

  AddItem('Settings...');
  AddItem('About Ridbowt Tray Flag...');

  AddSeparator;

  AddItem('Exit');

  ClientWidth := 240;
  UpdateHeight;
  Invalidate;
end;

procedure TFormTrayMenu.FormPaint(Sender: TObject);
var
  I: Integer;
  ItemRect, TextRect: TRect;
  BgColor, TextColor: TColor;
  EmojiKey, ItemText: string;
  EmojiImg: TGraphic;
begin
  Canvas.Brush.Color := THEME_BG_COLOR;
  Canvas.FillRect(ClientRect);

  for I := 0 to High(FItems) do
  begin
    ItemRect := GetItemRect(I);

    if FItems[I].IsSeparator then
    begin
      Canvas.Pen.Color := THEME_BORDER_COLOR;
      Canvas.Line(
        ItemRect.Left,
        (ItemRect.Top + ItemRect.Bottom) div 2,
        ItemRect.Right,
        (ItemRect.Top + ItemRect.Bottom) div 2
      );
      Continue;
    end;

    if (FHoverIndex = I) and FItems[I].Enabled then
      BgColor := THEME_SELECTION_COLOR
    else
      BgColor := THEME_BG_COLOR;

    // Отступы уже математически учтены в GetItemRect, поэтому 
    // просто заливаем фон строго в пределах ItemRect.
    Canvas.Brush.Color := BgColor;
    Canvas.FillRect(ItemRect);

    if FItems[I].Enabled then
      TextColor := THEME_TEXT_COLOR
    else
      TextColor := THEME_DISABLED_TEXT;

    Canvas.Font.Name := 'Inter 18pt Medium';
    Canvas.Font.Size := 10;
    Canvas.Font.Color := TextColor;

    TextRect := ItemRect;
    InflateRect(TextRect, -FItemPadding, 0);

    ItemText := FItems[I].Caption;
    SplitEmoji(FItems[I].Caption, EmojiKey, ItemText);
    EmojiImg := nil;
    if EmojiKey <> '' then
      EmojiImg := GetEmojiIcon(EmojiKey, EmojiIconSize);

    if EmojiImg <> nil then
    begin
      Canvas.Draw(TextRect.Left,
        ItemRect.Top + (ItemRect.Bottom - ItemRect.Top - EmojiImg.Height) div 2,
        EmojiImg);
      Inc(TextRect.Left, EmojiImg.Width + 6);
    end
    else
      ItemText := FItems[I].Caption;   // иконки нет: рисуем как раньше

    Canvas.TextRect(
      TextRect,
      TextRect.Left,
      ItemRect.Top + (ItemRect.Height - Canvas.TextHeight(ItemText)) div 2,
      ItemText
    );
  end;

  // 1. Clear the outermost pixel using the background color.
  Canvas.Brush.Color := THEME_BG_COLOR;
  Canvas.FrameRect(Rect(0, 0, ClientWidth, ClientHeight));

  // 2. Draw a subtle one-pixel border inside the outer edge.
  Canvas.Brush.Style := bsClear;
  Canvas.Pen.Color := $00505050;
  Canvas.Pen.Width := 1;
  Canvas.Rectangle(1, 1, ClientWidth - 1, ClientHeight - 1);

  Canvas.Brush.Style := bsSolid;
end;

procedure TFormTrayMenu.FormMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  // Только запоминаем, на каком пункте нажали. Действие будет по отпусканию.
  FPressedIndex := -1;

  if Button = mbLeft then
    FPressedIndex := GetItemAtPos(X, Y);
end;

procedure TFormTrayMenu.FormMouseUp(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  Index: Integer;
  Handler: TNotifyEvent;
  ValueStart: Integer;
begin
  // Правая кнопка закрывает меню тоже по отпусканию, иначе отпускание
  // уйдёт в окно под меню (например, в чужую иконку трея)
  if Button = mbRight then
  begin
    FPressedIndex := -1;
    Hide;
    Exit;
  end;

  if Button <> mbLeft then
    Exit;

  Index := GetItemAtPos(X, Y);

  // Срабатываем только если отпустили над тем же пунктом, где нажали
  if (Index < 0) or (Index <> FPressedIndex) then
  begin
    FPressedIndex := -1;
    Exit;
  end;

  FPressedIndex := -1;

  if not FItems[Index].Enabled then
    Exit;

  // Copy IP, City or Provider value to clipboard.
  if Index <= 2 then
  begin
    ValueStart := Pos(': ', FItems[Index].Caption);

    if ValueStart > 0 then
      Clipboard.AsText := Copy(FItems[Index].Caption, ValueStart + 2, MaxInt)
    else
      Clipboard.AsText := FItems[Index].Caption;

    Hide;
    Exit;
  end;

  Handler := FItems[Index].OnClick;
  Hide;                       // сначала скрываем меню
  if Assigned(Handler) then   // потом выполняем действие (Exit, Settings и т.д.)
    Handler(Self);
end;

procedure TFormTrayMenu.FormMouseMove(Sender: TObject; Shift: TShiftState;
  X, Y: Integer);
var
  NewHover: Integer;
begin
  NewHover := GetItemAtPos(X, Y);

  if NewHover <> FHoverIndex then
  begin
    FHoverIndex := NewHover;
    Invalidate;
  end;
end;

procedure TFormTrayMenu.FormHide(Sender: TObject);
begin
  FCloseTimer.Enabled := False;

  // «Поверх всех» нужно только пока меню видно. Сбрасываем, иначе окна,
  // открытые из меню (Настройки, О программе), остаются поверх всех.
  WinSetWindowPos(Handle, High(PtrUInt) - 1, 0, 0, 0, 0, $0013);
end;

procedure TFormTrayMenu.CloseTimerTick(Sender: TObject);
var
  P: TPoint;
begin
  if not Visible then
  begin
    FCloseTimer.Enabled := False;
    Exit;
  end;

  // Любая кнопка мыши нажата вне меню (рабочий стол, окно, панель задач)
  if ((GetAsyncKeyState(VK_LBUTTON) and $8000) <> 0) or
     ((GetAsyncKeyState(VK_RBUTTON) and $8000) <> 0) or
     ((GetAsyncKeyState(VK_MBUTTON) and $8000) <> 0) then
  begin
    GetCursorPos(P);
    if not PtInRect(BoundsRect, P) then
    begin
      FOutsideHideTick := GetTickCount64;
      Hide;
    end;
  end;
end;

procedure TFormTrayMenu.FormDeactivate(Sender: TObject);
begin
  // Пока открыто модальное окно (Настройки / О программе), LCL сразу
  // возвращает ему фокус, и меню закрывалось бы тут же. В этом случае меню
  // закрывается по клику снаружи (таймер).
  if Application.ModalLevel > 0 then
    Exit;

  FHoverIndex := -1;
  FPressedIndex := -1;
  Hide;
  Invalidate;
end;

procedure TFormTrayMenu.FormKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if Key = VK_ESCAPE then
    Hide;
end;

procedure TFormTrayMenu.ShowMenu(X, Y: Integer);
var
  WA: TRect;
  I, TextW, NewW: Integer;
begin
  // Клик по иконке трея при открытом меню: оно уже закрылось по клику снаружи,
  // повторно открывать его по отпусканию кнопки не нужно
  // if (FOutsideHideTick <> 0) and (GetTickCount64 - FOutsideHideTick < 400) then
  // begin
  //  FOutsideHideTick := 0;
  //  Exit;
  // end;

  FHoverIndex := -1;
  FPressedIndex := -1;

  // Если открыто модальное окно (Настройки / О программе), Windows отключает
  // остальные окна приложения. Включаем меню на уровне Windows.
  WinEnableWindow(Handle, True);

  // Гарантированно сбрасываем состояние перед показом
  Hide;

  // Рабочая область монитора, где находится курсор (без панели задач)
  WA := Screen.MonitorFromPoint(Point(X, Y)).WorkareaRect;

  // Подгоняем ширину под самый длинный пункт (шрифт как в FormPaint)
  Canvas.Font.Name := 'Inter 18pt Medium';
  Canvas.Font.Size := 10;
  NewW := 0;
  for I := 0 to High(FItems) do
    if not FItems[I].IsSeparator then
    begin
      TextW := GetItemContentWidth(I);
      if TextW > NewW then
        NewW := TextW;
    end;

  // + отступы пункта (2*8) + боковые отступы меню (2*8) + небольшой запас
  NewW := NewW + 2 * FItemPadding + 16 + 8;

  if NewW < 240 then NewW := 240;
  if NewW > WA.Right - WA.Left then
    NewW := WA.Right - WA.Left;

  ClientWidth := NewW;

  // 1. По умолчанию: левый верхний угол меню в точке курсора
  Left := X;
  Top := Y;

  // 2. Справа не хватает места: сдвигаем влево
  if Left + Width > WA.Right then
    Left := WA.Right - Width;

  // 3. Снизу не хватает места: открываем над курсором
  //    (нижний край меню в точке курсора)
  if Top + Height > WA.Bottom then
    Top := Y - Height;

  // 4. Меню может перекрывать панель задач, но не выходит за границы монитора
  if Left < WA.Left then
    Left := WA.Left;

  if Top < WA.Top then
    Top := WA.Top;

  Show;
  BringToFront;

  // Поверх всех окон, в том числе над панелью задач, и с фокусом: так меню
  // не прячется за панелью и за окнами других программ.
  WinSetWindowPos(Handle, High(PtrUInt), 0, 0, 0, 0, $0043);
  WinSetForegroundWindow(Handle);
  if CanFocus then
    SetFocus;

  Invalidate;
  FCloseTimer.Enabled := True;
end;

end.
