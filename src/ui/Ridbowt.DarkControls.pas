unit Ridbowt.DarkControls;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, ExtCtrls, Graphics, Mouse, Windows;

// A flat dark "button" built from TPanel: native TButton ignores colors
// on Windows, TPanel does not.
function CreateDarkButton(AParent: TWinControl; const ACaption: string;
  AOnClick: TNotifyEvent; ALeft, ATop, AWidth: Integer;
  AColor: TColor = clNone): TPanel;

implementation

uses
  Ridbowt.Themes;

const
  DARK_BUTTON_HEIGHT = 28;

type
  TDarkButtonHover = class
  public
    procedure CheckHover(Sender: TObject);
  end;

var
  GDarkButtonHover: TDarkButtonHover;

procedure TDarkButtonHover.CheckHover(Sender: TObject);
var
  P: TPoint;
  Panel: TPanel;
  NewColor: TColor;
begin
  if not (Sender is TTimer) then
    Exit;

  Panel := TPanel(TTimer(Sender).Owner);

  if not GetCursorPos(P) then
    Exit;

  P := Panel.ScreenToClient(P);

  if (P.X >= 0) and (P.Y >= 0) and
     (P.X < Panel.Width) and (P.Y < Panel.Height) then
    NewColor := THEME_SELECTION_COLOR
  else
    NewColor := TColor(Panel.Tag);

  if Panel.Color <> NewColor then
    Panel.Color := NewColor;
end;

function CreateDarkButton(AParent: TWinControl; const ACaption: string;
  AOnClick: TNotifyEvent; ALeft, ATop, AWidth: Integer;
  AColor: TColor): TPanel;
var
  HoverTimer: TTimer;
begin
  Result := TPanel.Create(AParent);
  Result.Parent := AParent;
  Result.Caption := ACaption;
  Result.BevelOuter := bvNone;
  if AColor = clNone then
    Result.Color := THEME_SELECTION_COLOR
  else
    Result.Color := AColor;
  Result.Tag := PtrInt(Result.Color);
  Result.Font.Name := 'Inter 18pt Medium';
  Result.Font.Size := 9;
  Result.Font.Color := THEME_TEXT_COLOR;
  Result.Cursor := crHandPoint;
  Result.Height := DARK_BUTTON_HEIGHT;
  Result.Width := AWidth;
  Result.Left := ALeft;
  Result.Top := ATop;
  Result.OnClick := AOnClick;
  HoverTimer := TTimer.Create(Result);
  HoverTimer.Interval := 30;
  HoverTimer.OnTimer := @GDarkButtonHover.CheckHover;
  HoverTimer.Enabled := True;
end;

initialization
  GDarkButtonHover := TDarkButtonHover.Create;

finalization
  GDarkButtonHover.Free;

end.