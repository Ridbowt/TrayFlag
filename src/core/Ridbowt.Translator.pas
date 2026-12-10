unit Ridbowt.Translator;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  TTranslator = class
  private
    FTranslations: TStringList;
    FCurrentLang: string;
    FDefaultLang: string;
    FAvailableLanguages: TStringList;
    FBaseDir: string;
    procedure ScanLanguages;
    procedure LoadFromFile(const APath: string);
  public
    constructor Create(const AI18nDir: string; const ADefaultLang: string = 'en');
    destructor Destroy; override;
    procedure LoadLanguage(const ALangCode: string);
    function Get(const AKey: string; const AParams: array of string): string; overload;
    function Get(const AKey: string): string; overload;
    property CurrentLang: string read FCurrentLang;
    property AvailableLanguages: TStringList read FAvailableLanguages;
  end;

function GetInitialLanguage(const AConfigLang: string): string;

implementation

uses
  {$IFDEF Windows}Windows,{$ENDIF}
  jsonparser, fpjson, FileUtil, Ridbowt.Paths, Ridbowt.Resources;

{ TTranslator }

constructor TTranslator.Create(const AI18nDir: string; const ADefaultLang: string);
begin
  inherited Create;
  FTranslations := TStringList.Create;
  FTranslations.CaseSensitive := True;
  FAvailableLanguages := TStringList.Create;
  FAvailableLanguages.CaseSensitive := False;
  FDefaultLang := ADefaultLang;
  FCurrentLang := ADefaultLang;
  FBaseDir := ExtractFileName(
    ExcludeTrailingPathDelimiter(AI18nDir)
  ) + PathDelim;
  ScanLanguages;
end;

destructor TTranslator.Destroy;
begin
  FTranslations.Free;
  FAvailableLanguages.Free;
  inherited Destroy;
end;

procedure TTranslator.ScanLanguages;
var
  Files: TStringList;
  I: Integer;
  Code: string;
begin
  FAvailableLanguages.Clear;

  Files := TStringList.Create;
  try
    ListResources(ExcludeTrailingPathDelimiter(FBaseDir), '.json', Files);

    for I := 0 to Files.Count - 1 do
    begin
      Code := ChangeFileExt(Files[I], '');
      if Code <> '' then
        FAvailableLanguages.AddPair(Code, UpperCase(Code));
    end;
  finally
    Files.Free;
  end;
end;

procedure TTranslator.LoadFromFile(const APath: string);
var
  J: TJSONData;
  Obj: TJSONObject;
  I: Integer;
  Key, Value: string;
  FileContent: string;
  ResourceStream: TStream;
  Content: TStringList;
begin
  FTranslations.Clear;

  if not ResourceExists(APath) then
    Exit;

  try
    ResourceStream := OpenResourceStream(APath);
    try
      Content := TStringList.Create;
      try
        Content.LoadFromStream(ResourceStream);
        FileContent := Content.Text;
      finally
        Content.Free;
      end;
    finally
      ResourceStream.Free;
    end;

    J := GetJSON(FileContent);
    try
      if J is TJSONObject then
      begin
        Obj := TJSONObject(J);
        for I := 0 to Obj.Count - 1 do
        begin
          Key := Trim(Obj.Names[I]);
          Value := Obj.Items[I].AsString;
          FTranslations.Values[Key] := Value;
        end;
      end;
    finally
      J.Free;
    end;
  except
    on E: Exception do
      FTranslations.Clear;
  end;
end;

procedure TTranslator.LoadLanguage(const ALangCode: string);
var
  Path: string;
begin
  if (ALangCode <> '') and (FAvailableLanguages.IndexOfName(ALangCode) >= 0) then
    FCurrentLang := ALangCode
  else
    FCurrentLang := FDefaultLang;

  Path := FBaseDir + FCurrentLang + '.json';
  LoadFromFile(Path);

  if (FTranslations.Count = 0) and (FCurrentLang <> FDefaultLang) then
  begin
    FCurrentLang := FDefaultLang;
    Path := FBaseDir + FDefaultLang + '.json';
    LoadFromFile(Path);
  end;
end;

function TTranslator.Get(const AKey: string; const AParams: array of string): string;
var
  I: Integer;
begin
  Result := FTranslations.Values[AKey];
  if Result = '' then
    Result := '<' + AKey + '>';

  I := 0;
  while I + 1 < Length(AParams) do
  begin
    Result := StringReplace(Result, '{' + AParams[I] + '}', AParams[I + 1], [rfReplaceAll]);
    Inc(I, 2);
  end;
end;

function TTranslator.Get(const AKey: string): string;
begin
  Result := FTranslations.Values[AKey];
  if Result = '' then
    Result := '<' + AKey + '>';
end;

{ GetInitialLanguage }

{$IFDEF Windows}
const
  LOCALE_SISO639LANGNAME = $00000059;
{$ENDIF}

function GetInitialLanguage(const AConfigLang: string): string;
{$IFDEF Windows}
var
  LCIDValue: DWORD;
  LangCode: array[0..9] of AnsiChar;
  RetLen: Integer;
begin
  if AConfigLang <> '' then
  begin
    Result := AConfigLang;
    Exit;
  end;

  try
    LCIDValue := GetUserDefaultLCID;
    FillChar(LangCode, SizeOf(LangCode), 0);
    RetLen := GetLocaleInfoA(LCIDValue, LOCALE_SISO639LANGNAME, @LangCode[0], SizeOf(LangCode));
    if RetLen > 0 then
      Result := LowerCase(string(LangCode))
    else
      Result := 'en';
  except
    Result := 'en';
  end;
end;
{$ELSE}
begin
  if AConfigLang <> '' then
    Result := AConfigLang
  else
    Result := 'en';
end;
{$ENDIF}

end.
