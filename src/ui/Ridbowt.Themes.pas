unit Ridbowt.Themes;

{$mode objfpc}{$H+}

interface

uses
  Graphics;

const
  { --- Main colors: Obsidian Blue --- }
  THEME_BG_COLOR = $00321B17;        // RGB(23, 27, 50)
  THEME_TEXT_COLOR = $00FFF0F4;      // RGB(244, 240, 255)
  THEME_BORDER_COLOR = $00774D3B;    // RGB(59, 77, 119)
  THEME_DISABLED_TEXT = $00D2AEB8;   // RGB(184, 174, 210)
  THEME_SELECTION_COLOR = $005A3629; // RGB(41, 54, 90)
  THEME_LINK_COLOR = $00D2AEB8;     // RGB(184, 174, 210)

  { --- Button colors: Obsidian Blue (BGR format) --- }
  BTN_OK_BG = $009A705E;
  BTN_OK_HOVER = $00B38370;
  BTN_OK_PRESSED = $00855F50;

  BTN_CANCEL_BG = $005C5140;
  BTN_CANCEL_HOVER = $006D6250;
  BTN_CANCEL_PRESSED = $004D4435;

  BTN_INFO_BG = $00866D4F;
  BTN_INFO_HOVER = $00977F60;
  BTN_INFO_PRESSED = $00745C40;

  BTN_UPDATE_BG = $00B36F45;
  BTN_UPDATE_HOVER = $00C78359;
  BTN_UPDATE_PRESSED = $009A5B38;

type
  TButtonStyle = (bsOK, bsCancel, bsInfo, bsUpdate);

// Returns background color for a button style
function GetButtonColor(AStyle: TButtonStyle; AState: Integer): TColor;

implementation

function GetButtonColor(AStyle: TButtonStyle; AState: Integer): TColor;
begin
  case AStyle of
    bsOK:
      case AState of
        0: Result := BTN_OK_BG;
        1: Result := BTN_OK_HOVER;
        2: Result := BTN_OK_PRESSED;
      else
        Result := BTN_OK_BG;
      end;
    bsCancel:
      case AState of
        0: Result := BTN_CANCEL_BG;
        1: Result := BTN_CANCEL_HOVER;
        2: Result := BTN_CANCEL_PRESSED;
      else
        Result := BTN_CANCEL_BG;
      end;
    bsInfo:
      case AState of
        0: Result := BTN_INFO_BG;
        1: Result := BTN_INFO_HOVER;
        2: Result := BTN_INFO_PRESSED;
      else
        Result := BTN_INFO_BG;
      end;
    bsUpdate:
      case AState of
        0: Result := BTN_UPDATE_BG;
        1: Result := BTN_UPDATE_HOVER;
        2: Result := BTN_UPDATE_PRESSED;
      else
        Result := BTN_UPDATE_BG;
      end;
  else
    Result := BTN_CANCEL_BG;
  end;
end;

end.