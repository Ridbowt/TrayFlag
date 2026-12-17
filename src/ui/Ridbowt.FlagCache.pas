unit Ridbowt.FlagCache;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Graphics;

type
  TFlagCache = class
  private
    FCache: TStringList;
    FBaseDir: string;
    FUseResources: Boolean;
  public
    constructor Create(const AFlagsDir: string; AUseResources: Boolean = False);
    destructor Destroy; override;
    function GetFlag(const ACode: string; ASize: Integer = 32): TBitmap;
    procedure Clear;
  end;

var
  FlagCache: TFlagCache;

implementation

uses
  {$IFDEF MSWINDOWS}Windows,{$ENDIF}
  Types,                     // Rect(), TRect
  FPReadPNG, Ridbowt.Constants, Ridbowt.Resources;

{ TFlagCache }

constructor TFlagCache.Create(const AFlagsDir: string; AUseResources: Boolean);
begin
  inherited Create;
  FCache := TStringList.Create;
  FCache.CaseSensitive := True;
  FBaseDir := ExtractFileName(
    ExcludeTrailingPathDelimiter(AFlagsDir)
  ) + PathDelim;
  FUseResources := False;
end;

destructor TFlagCache.Destroy;
begin
  Clear;
  FCache.Free;
  inherited Destroy;
end;

// IMPORTANT: use Graphics.TBitmap in the signature, otherwise Windows.BITMAP will mask the name
function TFlagCache.GetFlag(const ACode: string; ASize: Integer): Graphics.TBitmap;
var
  Key: string;
  Index: Integer;
  SourcePicture: TPicture;
  Path: string;
  RS: TStream;
  ResName: string;
  Scale: Double;
  SrcW, SrcH: Integer;
  NewW, NewH, OffX, OffY: Integer;
begin
  // Check the cache
  Key := UpperCase(ACode) + '_' + IntToStr(ASize);
  Index := FCache.IndexOf(Key);

  if Index >= 0 then
  begin
    Result := Graphics.TBitmap(FCache.Objects[Index]);
    Exit;
  end;

  // Load the flag
  SourcePicture := TPicture.Create;
  try
    Path := FBaseDir + LowerCase(ACode) + '.png';

    if not ResourceExists(Path) then
      Path := FBaseDir + 'xx.png';

    if not ResourceExists(Path) then
      raise Exception.CreateFmt(
        'Flag resource not found for "%s"', [ACode]
      );

    RS := OpenResourceStream(Path);
    try
      SourcePicture.LoadFromStream(RS);
    finally
      RS.Free;
    end;

    SrcW := SourcePicture.Width;
    SrcH := SourcePicture.Height;

    if (SrcW <= 0) or (SrcH <= 0) then
      raise Exception.CreateFmt('Invalid flag image size for "%s"', [ACode]);

    // Create the target bitmap and fill the background with the "transparent" color
    Result := Graphics.TBitmap.Create;
    Result.SetSize(ASize, ASize);
    Result.Canvas.Brush.Color := clFuchsia;
    Result.Canvas.FillRect(0, 0, ASize, ASize);
    Result.Transparent := True;
    Result.TransparentColor := clFuchsia;

    // Scale while preserving proportions
    if SrcW >= SrcH then
      Scale := ASize / SrcW
    else
      Scale := ASize / SrcH;

    NewW := Round(SrcW * Scale);
    NewH := Round(SrcH * Scale);

    if NewW > ASize then NewW := ASize;
    if NewH > ASize then NewH := ASize;

    OffX := (ASize - NewW) div 2;
    OffY := (ASize - NewH) div 2;

    Result.Canvas.StretchDraw(
      Rect(OffX, OffY, OffX + NewW, OffY + NewH),
      SourcePicture.Graphic);
  finally
    SourcePicture.Free;
  end;

  // Add to the cache
  FCache.AddObject(Key, Result);
end;

procedure TFlagCache.Clear;
var
  I: Integer;
begin
  for I := 0 to FCache.Count - 1 do
    if FCache.Objects[I] <> nil then
      Graphics.TBitmap(FCache.Objects[I]).Free;
  FCache.Clear;
end;

initialization
  FlagCache := nil;

finalization
  if FlagCache <> nil then
    FlagCache.Free;

end.
