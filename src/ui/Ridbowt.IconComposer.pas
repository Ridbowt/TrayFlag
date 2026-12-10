unit Ridbowt.IconComposer;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Graphics, Ridbowt.FlagCache;

// Creates a 32x32 TIcon for the system tray.
// If AIsWarp is True, draws an orange indicator dot in the bottom-right corner.
function ComposeTrayIcon(const ACountryCode: string; AIsWarp: Boolean): TIcon;

implementation

uses
  Types, Ridbowt.Constants;

function ComposeTrayIcon(const ACountryCode: string; AIsWarp: Boolean): TIcon;
var
  FlagBitmap: Graphics.TBitmap;
  IconSize: Integer;
  DotRect: TRect;
begin
  Result := TIcon.Create;
  IconSize := 32; // Tray icons look best at 32x32

  // 1. Get the base flag from cache
  FlagBitmap := Graphics.TBitmap(FlagCache.GetFlag(ACountryCode, IconSize));

  // 2. Assign to result icon
  Result.Assign(FlagBitmap);

  // 3. Draw WARP indicator if needed
  if AIsWarp then
  begin
    // Ensure we have a canvas to draw on
    Result.Width := IconSize;
    Result.Height := IconSize;

    // Dot specs: 7px diameter, 1px margin from edge.
    // For 32x32: Right/Bottom edge is 31. 
    // 31 - 7 = 24. So rect is (24, 24, 31, 31).
    // We use 23..30 to account for the 2px pen width so it doesn't clip.
    DotRect := Rect(23, 23, 30, 30);

    Result.Canvas.Pen.Color := $002B2B2B; // Dark border (#2B2B2B in BGR)
    Result.Canvas.Pen.Width := 2;
    Result.Canvas.Brush.Color := $00008CFF; // Bright orange (#FF8C00 in BGR)
    
    Result.Canvas.Ellipse(DotRect);
  end;
end;

end.