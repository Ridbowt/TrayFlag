unit Ridbowt.Emoji;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Graphics, Forms, Controls, StdCtrls, ExtCtrls;

{ Размер иконки в пикселях с учётом DPI экрана (16 при 96 DPI). }
function EmojiIconSize: Integer;

{ Отделяет ведущий эмодзи от текста:
    '⚙️ Настройки...'  ->  Key = '2699', Text = 'Настройки...'
  Если строка не начинается с эмодзи, Key = '' и Text = S. }
procedure SplitEmoji(const S: string; out Key, Text: string);

{ Текст без ведущего эмодзи (для заголовков окон: в заголовке цвет невозможен). }
function StripEmoji(const S: string): string;

{ Возвращает цветную PNG-иконку (кэшируется) или nil, если файла нет.
  Объект принадлежит кэшу, освобождать его не нужно. }
function GetEmojiIcon(const Key: string; ASize: Integer): TGraphic;

{ Папка с иконками. По умолчанию: <папка exe>\resources\icons\emoji\ }
procedure SetEmojiDir(const ADir: string);

{ Подпись TLabel: цветная иконка слева, текст правее. Повторные вызовы безопасны.
  Если иконки нет, показывается исходная подпись с обычным эмодзи. }
procedure SetLabelEmoji(ALabel: TLabel; const ACaption: string);

{ Подпись TCheckBox: иконка слева от флажка. Повторные вызовы безопасны. }
procedure SetCheckEmoji(ACheck: TCheckBox; const ACaption: string);

{ Кнопка-панель (TPanel): иконка и текст вместе по центру.
  Клики по иконке и тексту передаются в APanel.OnClick. }
procedure SetPanelEmoji(APanel: TPanel; const ACaption: string);

implementation

uses
  Ridbowt.Resources;

const
  // Размеры, которые лежат в resources\icons\emoji\<размер>\<код>.png
  ICON_SIZES: array[0..3] of Integer = (16, 20, 24, 32);
  ICON_GAP = 6;   // зазор между иконкой и текстом

var
  GDir: string;
  GCache: TStringList;
  GUseCustomDir: Boolean = False;

function EmojiIconSize: Integer;
begin
  Result := (16 * Screen.PixelsPerInch + 48) div 96;
end;

{ Декодирует первый символ UTF-8. Len = 0, если строка пустая или битая. }
function FirstCodepoint(const S: string; out Len: Integer): Cardinal;
var
  B: Byte;
  I: Integer;
begin
  Result := 0;
  Len := 0;
  if S = '' then
    Exit;

  B := Ord(S[1]);
  if B < $80 then
  begin
    Result := B;
    Len := 1;
    Exit;
  end
  else if (B and $E0) = $C0 then
  begin
    Len := 2;
    Result := B and $1F;
  end
  else if (B and $F0) = $E0 then
  begin
    Len := 3;
    Result := B and $0F;
  end
  else if (B and $F8) = $F0 then
  begin
    Len := 4;
    Result := B and $07;
  end
  else
    Exit;

  if Length(S) < Len then
  begin
    Len := 0;
    Result := 0;
    Exit;
  end;

  for I := 2 to Len do
    Result := (Result shl 6) or (Ord(S[I]) and $3F);
end;

procedure SplitEmoji(const S: string; out Key, Text: string);
var
  CP: Cardinal;
  L, P: Integer;
begin
  Key := '';
  Text := S;

  CP := FirstCodepoint(S, L);
  // Латиница и кириллица лежат ниже U+2100, эмодзи выше
  if (L = 0) or (CP < $2100) then
    Exit;

  Key := LowerCase(IntToHex(CP, 1));
  P := L + 1;

  // Пропускаем селектор вариации U+FE0F (байты EF B8 8F), он есть у ⚙️ ℹ️ ⏱️
  if (Length(S) >= P + 2) and (S[P] = #$EF) and (S[P + 1] = #$B8)
     and (S[P + 2] = #$8F) then
    Inc(P, 3);

  // Пробелы между эмодзи и текстом
  while (P <= Length(S)) and (S[P] = ' ') do
    Inc(P);

  Text := Copy(S, P, MaxInt);
end;

function StripEmoji(const S: string): string;
var
  Key, Txt: string;
begin
  SplitEmoji(S, Key, Txt);
  Result := Txt;
end;

function PickSize(ASize: Integer): Integer;
var
  I: Integer;
begin
  Result := ICON_SIZES[High(ICON_SIZES)];
  for I := Low(ICON_SIZES) to High(ICON_SIZES) do
    if ICON_SIZES[I] >= ASize then
    begin
      Result := ICON_SIZES[I];
      Exit;
    end;
end;

function GetEmojiIcon(const Key: string; ASize: Integer): TGraphic;
var
  Sz, Idx: Integer;
  CacheKey, Path: string;
  Png: TPortableNetworkGraphic;
  Stream: TStream;
begin
  Result := nil;
  if Key = '' then
    Exit;

  Sz := PickSize(ASize);
  CacheKey := IntToStr(Sz) + '/' + Key;

  Idx := GCache.IndexOf(CacheKey);
  if Idx >= 0 then
  begin
    Result := TGraphic(GCache.Objects[Idx]);
    Exit;
  end;

  Png := nil;
  Stream := nil;

  if GUseCustomDir then
  begin
    Path := GDir + IntToStr(Sz) + PathDelim + Key + '.png';

    if FileExists(Path) then
      Stream := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
  end
  else
  begin
    Path := 'icons' + PathDelim + 'emoji' + PathDelim +
      IntToStr(Sz) + PathDelim + Key + '.png';

    if ResourceExists(Path) then
      Stream := OpenResourceStream(Path);
  end;

  if Stream <> nil then
  begin
    Png := TPortableNetworkGraphic.Create;
    try
      Png.LoadFromStream(Stream);
    except
      FreeAndNil(Png);
    end;
    Stream.Free;
  end;

  GCache.AddObject(CacheKey, Png);
  Result := Png;
end;

procedure SetEmojiDir(const ADir: string);
begin
  GDir := IncludeTrailingPathDelimiter(ADir);
  GUseCustomDir := True;
  GCache.Clear;
end;

{ ---------- Внешние иконки рядом с метками и флажками ---------- }

{ Ищет картинку-иконку, которая принадлежит AOwnerCtl (связь через Tag). }
function FindSideImage(AOwnerCtl: TControl): TImage;
var
  I: Integer;
  P: TWinControl;
begin
  Result := nil;
  P := AOwnerCtl.Parent;
  if P = nil then
    Exit;
  for I := 0 to P.ControlCount - 1 do
    if (P.Controls[I] is TImage) and
       (P.Controls[I].Tag = PtrInt(Pointer(AOwnerCtl))) then
    begin
      Result := TImage(P.Controls[I]);
      Exit;
    end;
end;

{ Общая часть для TLabel и TCheckBox: ставит иконку на место AControl и
  сдвигает сам AControl вправо. Возвращает False, если иконки нет. }
function PlaceSideIcon(AControl: TControl; const AKey: string): Boolean;
var
  G: TGraphic;
  Img: TImage;
  BaseLeft: Integer;
begin
  G := GetEmojiIcon(AKey, EmojiIconSize);
  Img := FindSideImage(AControl);

  // Исходная левая позиция: у уже созданной иконки или у самого контрола
  if Img <> nil then
    BaseLeft := Img.Left
  else
    BaseLeft := AControl.Left;

  if G = nil then
  begin
    if Img <> nil then
    begin
      AControl.Left := BaseLeft;
      Img.Free;
    end;
    Result := False;
    Exit;
  end;

  if Img = nil then
  begin
    Img := TImage.Create(AControl.Owner);
    Img.Parent := AControl.Parent;
    Img.Tag := PtrInt(Pointer(AControl));
    Img.Transparent := True;
  end;

  Img.Picture.Assign(G);
  Img.SetBounds(BaseLeft,
    AControl.Top + (AControl.Height - G.Height) div 2, G.Width, G.Height);
  AControl.Left := BaseLeft + G.Width + ICON_GAP;
  Result := True;
end;

procedure SetLabelEmoji(ALabel: TLabel; const ACaption: string);
var
  Key, Txt: string;
begin
  SplitEmoji(ACaption, Key, Txt);
  if PlaceSideIcon(ALabel, Key) then
    ALabel.Caption := Txt
  else
    ALabel.Caption := ACaption;
end;

procedure SetCheckEmoji(ACheck: TCheckBox; const ACaption: string);
var
  Key, Txt: string;
begin
  SplitEmoji(ACaption, Key, Txt);

  // Скрываем флажок на время правки: так Windows не оставляет на нём
  // «хвост» старого текста под новым
  ACheck.Visible := False;
  try
    if PlaceSideIcon(ACheck, Key) then
      ACheck.Caption := Txt
    else
      ACheck.Caption := ACaption;
  finally
    ACheck.Visible := True;
  end;
  ACheck.Invalidate;
end;

{ ---------- Кнопка-панель ---------- }

procedure SetPanelEmoji(APanel: TPanel; const ACaption: string);
var
  Key, Txt: string;
  G: TGraphic;
  Img: TImage;
  Lbl: TLabel;
  I, TW, TH, Total, X0: Integer;
begin
  // Убираем иконку и текст, созданные прошлым вызовом
  for I := APanel.ControlCount - 1 downto 0 do
    if APanel.Controls[I].Tag = PtrInt(Pointer(APanel)) then
      APanel.Controls[I].Free;

  SplitEmoji(ACaption, Key, Txt);
  G := GetEmojiIcon(Key, EmojiIconSize);
  if G = nil then
  begin
    APanel.Caption := ACaption;
    Exit;
  end;

  APanel.Caption := '';

  APanel.Canvas.Font.Assign(APanel.Font);
  TW := APanel.Canvas.TextWidth(Txt);
  TH := APanel.Canvas.TextHeight(Txt);
  Total := G.Width + ICON_GAP + TW;
  X0 := (APanel.ClientWidth - Total) div 2;
  if X0 < 4 then
    X0 := 4;

  Img := TImage.Create(APanel);
  Img.Parent := APanel;
  Img.Tag := PtrInt(Pointer(APanel));
  Img.Transparent := True;
  Img.Picture.Assign(G);
  Img.Cursor := APanel.Cursor;
  Img.OnClick := APanel.OnClick;
  Img.SetBounds(X0, (APanel.ClientHeight - G.Height) div 2, G.Width, G.Height);

  Lbl := TLabel.Create(APanel);
  Lbl.Parent := APanel;
  Lbl.Tag := PtrInt(Pointer(APanel));
  Lbl.AutoSize := False;
  Lbl.Transparent := True;
  Lbl.ParentFont := True;
  Lbl.Cursor := APanel.Cursor;
  Lbl.OnClick := APanel.OnClick;
  Lbl.Caption := Txt;
  Lbl.SetBounds(X0 + G.Width + ICON_GAP, (APanel.ClientHeight - TH) div 2,
    TW + 2, TH);
end;

initialization
  GCache := TStringList.Create;
  GCache.OwnsObjects := True;
  GDir := ExtractFilePath(ParamStr(0)) + 'resources' + PathDelim + 'icons' +
    PathDelim + 'emoji' + PathDelim;

finalization
  GCache.Free;

end.