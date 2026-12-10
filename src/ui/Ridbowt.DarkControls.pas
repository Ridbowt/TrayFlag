unit Ridbowt.DarkControls;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, ExtCtrls, Graphics;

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
    procedure MouseEnter(Sender: TObject);
    procedure MouseLeave(Sender: TObject);
  end;

var
  GDarkButtonHover: TDarkButtonHover;

procedure TDarkButtonHover.MouseEnter(Sender: TObject);
begin
  if Sender is TPanel then
    TPanel(Sender).Color := THEME_BORDER_COLOR;
end;

procedure TDarkButtonHover.MouseLeave(Sender: TObject);
begin
  if Sender is TPanel then
    TPanel(Sender).Color := TColor(TPanel(Sender).Tag);
end;

function CreateDarkButton(AParent: TWinControl; const ACaption: string;
  AOnClick: TNotifyEvent; ALeft, ATop, AWidth: Integer;
  AColor: TColor): TPanel;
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
  Result.OnMouseEnter := @GDarkButtonHover.MouseEnter;
  Result.OnMouseLeave := @GDarkButtonHover.MouseLeave;
end;

initialization
  GDarkButtonHover := TDarkButtonHover.Create;

finalization
  GDarkButtonHover.Free;

end.