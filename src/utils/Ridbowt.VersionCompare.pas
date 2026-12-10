unit Ridbowt.VersionCompare;

{$mode objfpc}{$H+}

interface

// Compares two version strings like '1.18.0' and '2.0.0'.
// Returns: -1 if A < B, 0 if A = B, 1 if A > B
function CompareVersions(const A, B: string): Integer;

// Returns True if Latest is strictly newer than Current
function IsNewerVersion(const Current, Latest: string): Boolean;

implementation

uses
  SysUtils, Math;

function CompareVersions(const A, B: string): Integer;
var
  I, MaxLen: Integer;
  PartA, PartB: Integer;
  PartsA, PartsB: TStringArray;
begin
  PartsA := A.Split(['.']);
  PartsB := B.Split(['.']);
  MaxLen := Max(Length(PartsA), Length(PartsB));

  for I := 0 to MaxLen - 1 do
  begin
    if I < Length(PartsA) then
      PartA := StrToIntDef(Trim(PartsA[I]), 0)
    else
      PartA := 0;

    if I < Length(PartsB) then
      PartB := StrToIntDef(Trim(PartsB[I]), 0)
    else
      PartB := 0;

    if PartA < PartB then
    begin
      Result := -1;
      Exit;
    end
    else if PartA > PartB then
    begin
      Result := 1;
      Exit;
    end;
  end;

  Result := 0;
end;

function IsNewerVersion(const Current, Latest: string): Boolean;
begin
  Result := CompareVersions(Current, Latest) = -1;
end;

end.
