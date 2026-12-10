unit Ridbowt.Themes;

{$mode objfpc}{$H+}

interface

uses
  Graphics;

const
  { --- Main colors --- }
  THEME_BG_COLOR = $002D2D2D;       // Graphite background
  THEME_TEXT_COLOR = $00F0F0F0;     // Light text
  THEME_BORDER_COLOR = $00606060;   // Border/separator
  THEME_DISABLED_TEXT = $00909090;  // Disabled text
  THEME_SELECTION_COLOR = $009C5A00; // Blue selection (BGR format)
  THEME_LINK_COLOR = $00FFB66C;     // Links (#6CB6FF in BGR)

  { --- Button colors (BGR format) --- }
  BTN_OK_BG = $00FF9933;
  BTN_OK_HOVER = $00FFAA44;
  BTN_OK_PRESSED = $00EE8822;

  BTN_CANCEL_BG = $00777777;
  BTN_CANCEL_HOVER = $00888888;
  BTN_CANCEL_PRESSED = $00666666;

  BTN_INFO_BG = $00AA8844;
  BTN_INFO_HOVER = $00BB9955;
  BTN_INFO_PRESSED = $00997733;

  BTN_UPDATE_BG = $0045A728;
  BTN_UPDATE_HOVER = $00388821;
  BTN_UPDATE_PRESSED = $00347E1E;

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