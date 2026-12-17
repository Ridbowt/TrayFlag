unit Ridbowt.Emoji;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Graphics, Forms, Controls, StdCtrls, ExtCtrls;

{ Icon size in pixels, adjusted for the screen DPI (16 at 96 DPI). }
function EmojiIconSize: Integer;

{ Separates the leading emoji from the text:
    '⚙️ Settings...'  ->  Key = '2699', Text = 'Settings...'
  If the string does not start with an emoji, Key = '' and Text = S. }
procedure SplitEmoji(const S: string; out Key, Text: string);

{ Text without the leading emoji (for window titles: color is not possible in the title). }
function StripEmoji(const S: string): string;

{ Returns a colored PNG icon (cached) or nil if the file is missing.
  The object belongs to the cache and does not need to be freed. }
function GetEmojiIcon(const Key: string; ASize: Integer): TGraphic;

{ Folder containing icons. Default: <exe folder>\resources\icons\emoji\ }
procedure SetEmojiDir(const ADir: string);

{ TLabel caption: colored icon on the left, text on the right. Repeated calls are safe.
  If the icon is missing, the original caption with a regular emoji is shown. }
procedure SetLabelEmoji(ALabel: TLabel; const ACaption: string);

{ TCheckBox caption: icon to the left of the check box. Repeated calls are safe. }
procedure SetCheckEmoji(ACheck: TCheckBox; const ACaption: string);

{ Panel button (TPanel): icon and text centered together.
  Clicks on the icon and text are forwarded to APanel.OnClick. }
procedure SetPanelEmoji(APanel: TPanel; const ACaption: string);

implementation

uses
  Ridbowt.Resources;

const
  // Sizes stored in resources\icons\emoji\<size>\<code>.png
  ICON_SIZES: array[0..3] of Integer = (16, 20, 24, 32);
  ICON_GAP = 6;   // gap between the icon and text

var
  GDir: string;
  GCache: TStringList;
  GUseCustomDir: Boolean = False;

function EmojiIconSize: Integer;
begin
  Result := (16 * Screen.PixelsPerInch + 48) div 96;
end;

{ Decodes the first UTF-8 character. Len = 0 if the string is empty or malformed. }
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
  // Latin and Cyrillic characters are below U+2100; emojis are above
  if (L = 0) or (CP < $2100) then
    Exit;

  Key := LowerCase(IntToHex(CP, 1));
  P := L + 1;

  // Skip the U+FE0F variation selector (bytes EF B8 8F), present in ⚙️ ℹ️ ⏱️
  if (Length(S) >= P + 2) and (S[P] = #$EF) and (S[P + 1] = #$B8)
     and (S[P + 2] = #$8F) then
    Inc(P, 3);

  // Spaces between the emoji and text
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

{ ---------- External icons beside labels and check boxes ---------- }

{ Finds the icon image that belongs to AOwnerCtl (linked through Tag). }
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

{ Shared code for TLabel and TCheckBox: places the icon beside AControl and
  moves AControl itself to the right. Returns False if the icon is missing. }
function PlaceSideIcon(AControl: TControl; const AKey: string): Boolean;
var
  G: TGraphic;
  Img: TImage;
  BaseLeft: Integer;
begin
  G := GetEmojiIcon(AKey, EmojiIconSize);
  Img := FindSideImage(AControl);

  // Original left position: of the existing icon or of the control itself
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

  // Hide the check box while editing: this prevents Windows from leaving a
  // "tail" of the old text beneath the new text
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

{ ---------- Panel button ---------- }

procedure SetPanelEmoji(APanel: TPanel; const ACaption: string);
var
  Key, Txt: string;
  G: TGraphic;
  Img: TImage;
  Lbl: TLabel;
  I, TW, TH, Total, X0: Integer;
begin
  // Remove the icon and text created by the previous call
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