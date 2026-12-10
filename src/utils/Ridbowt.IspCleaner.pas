unit Ridbowt.IspCleaner;

{$mode objfpc}{$H+}

interface

// Cleans ISP name by removing AS numbers, legal suffixes, and extra punctuation.
// Returns 'N/A' if the result is empty.
function CleanIspName(const AIspName: string): string;

implementation

uses
  SysUtils, RegExpr;

const
  ISP_UNKNOWN = 'N/A';

function CleanIspName(const AIspName: string): string;
var
  Regex: TRegExpr;
  WordPattern: string;
begin
  if Trim(AIspName) = '' then
  begin
    Result := ISP_UNKNOWN;
    Exit;
  end;

  Result := AIspName;

  Regex := TRegExpr.Create;
  try
    Regex.ModifierI := True; // case-insensitive

    // Step 1: Remove AS numbers (e.g. "AS12345")
    Regex.Expression := '\bAS\d+\b';
    Result := Regex.Replace(Result, '', False);

    // Step 2: Remove legal / corporate suffixes
    WordPattern :=
      '\b(?:PJSC|LLC|Ltd|Inc|Corp|Corporation|Company|Co|' +
      'Public Joint Stock Company|Limited Liability Company|' +
      'Joint Stock Company|Open Joint Stock Company|' +
      'Private Limited Company|PLC|GmbH|AG|SA|S\.A\.|S\.P\.A\.|S\.R\.L\.|' +
      'Internet Service Provider|ISP|Telecommunications|Communications|' +
      'Network|Solutions|Technologies|Services|Group|Holding|' +
      'LLP|LP|PC|SC|O\.O\.O\.|ZAO|OAO|PAO|JSC|CJSC)\b\.?\s*';
    Regex.Expression := WordPattern;
    Result := Regex.Replace(Result, '', False);
  finally
    Regex.Free;
  end;

  // Step 3: Collapse multiple spaces into one
  while Pos('  ', Result) > 0 do
    Result := StringReplace(Result, '  ', ' ', [rfReplaceAll]);

  // Step 4: Trim and strip leading/trailing " -.,"
  Result := Trim(Result);
  while (Length(Result) > 0) and (Result[Length(Result)] in [' ', '-', '.', ',']) do
    Delete(Result, Length(Result), 1);
  while (Length(Result) > 0) and (Result[1] in [' ', '-', '.', ',']) do
    Delete(Result, 1, 1);
  Result := Trim(Result);

  if Result = '' then
    Result := ISP_UNKNOWN;
end;

end.