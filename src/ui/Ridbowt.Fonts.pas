unit Ridbowt.Fonts;

{$mode objfpc}{$H+}

interface

function LoadAppFonts(const AFontDirectory: string): Boolean;
procedure UnloadAppFonts;

implementation

uses
  Classes, SysUtils, Ridbowt.Resources;

{$IFDEF WINDOWS}
function AddFontResourceExW(
  lpszFilename: PWideChar;
  fl: DWORD;
  pdv: Pointer
): Integer; stdcall; external 'gdi32.dll' name 'AddFontResourceExW';

function RemoveFontResourceExW(
  lpszFilename: PWideChar;
  fl: DWORD;
  pdv: Pointer
): LongBool; stdcall; external 'gdi32.dll' name 'RemoveFontResourceExW';
{$ENDIF}

const
  FR_PRIVATE = $10;

var
  LoadedFonts: TStringList = nil;

function LoadAppFonts(const AFontDirectory: string): Boolean;
const
  FontFiles: array[0..2] of string = (
    'Inter_18pt-Regular.ttf',
    'Inter_18pt-Medium.ttf',
    'Inter_18pt-SemiBold.ttf'
  );
var
  I: Integer;
  FontPath: string;
begin
  Result := False;

  {$IFDEF WINDOWS}
  if LoadedFonts = nil then
    LoadedFonts := TStringList.Create;

  for I := Low(FontFiles) to High(FontFiles) do
  begin
    FontPath := IncludeTrailingPathDelimiter(AFontDirectory) +
      FontFiles[I];

    if not FileExists(FontPath) then
    begin
      if not ResourceExists('fonts\' + FontFiles[I]) then
        Continue;

      FontPath := ExtractResourceToTempFile(
        'fonts\' + FontFiles[I]
      );
    end;

    if AddFontResourceExW(
      PWideChar(UnicodeString(FontPath)),
      FR_PRIVATE,
      nil
    ) > 0 then
    begin
      LoadedFonts.Add(FontPath);
      Result := True;
    end;
  end;
  {$ENDIF}
end;

procedure UnloadAppFonts;
var
  I: Integer;
begin
  {$IFDEF WINDOWS}
  if LoadedFonts = nil then
    Exit;

  for I := LoadedFonts.Count - 1 downto 0 do
  begin
    RemoveFontResourceExW(
      PWideChar(UnicodeString(LoadedFonts[I])),
      FR_PRIVATE,
      nil
    );
  end;

  LoadedFonts.Free;
  LoadedFonts := nil;
  {$ENDIF}
end;

end.