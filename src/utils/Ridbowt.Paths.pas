unit Ridbowt.Paths;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

// Directory where the application EXE is located
function GetAppDirectory: string;

// Directory where application settings and log files are stored.
function GetDataDirectory: string;

// Default settings directory in %APPDATA%.
function GetAppDataDirectory: string;

// Path to the INI file.
function GetIniFilePath: string;

// Returns True when the INI file is stored next to the EXE.
function IsPortableMode: Boolean;

// Path to the updater EXE (next to main EXE)
function GetUpdaterPath: string;

// Checks if a directory is writable
function IsDirectoryWritable(const APath: string): Boolean;

implementation

uses
  Ridbowt.Constants;

function GetAppDirectory: string;
begin
  Result := ExtractFilePath(ParamStr(0));
end;

function IsDirectoryWritable(const APath: string): Boolean;
var
  TestFile: string;
  FileStream: TFileStream;
begin
  Result := False;
  TestFile := IncludeTrailingPathDelimiter(APath) + '.write_test';
  try
    FileStream := TFileStream.Create(TestFile, fmCreate);
    try
      Result := True;
    finally
      FileStream.Free;
    end;
    DeleteFile(TestFile);
  except
    Result := False;
  end;
end;

function GetAppDataDirectory: string;
var
  AppDataDir: string;
begin
  AppDataDir := GetEnvironmentVariable('APPDATA');

  if AppDataDir = '' then
    Exit('');

  Result := IncludeTrailingPathDelimiter(AppDataDir) + APP_FILE;

  if not DirectoryExists(Result) then
    ForceDirectories(Result);

  Result := IncludeTrailingPathDelimiter(Result);
end;

function GetDataDirectory: string;
var
  PortableIni: string;
begin
  PortableIni := IncludeTrailingPathDelimiter(GetAppDirectory) +
    APP_FILE + '.ini';

  // An existing INI next to the EXE means Portable Mode.
  if FileExists(PortableIni) then
    Result := IncludeTrailingPathDelimiter(GetAppDirectory)
  else
    Result := GetAppDataDirectory;

  // Fallback only if APPDATA is unavailable.
  if Result = '' then
    Result := IncludeTrailingPathDelimiter(GetAppDirectory);
end;

function GetIniFilePath: string;
begin
  Result := IncludeTrailingPathDelimiter(GetDataDirectory) +
    APP_FILE + '.ini';
end;

function IsPortableMode: Boolean;
begin
  Result := SameText(
    ExcludeTrailingPathDelimiter(GetDataDirectory),
    ExcludeTrailingPathDelimiter(GetAppDirectory)
  );
end;

function GetUpdaterPath: string;
begin
  Result := GetAppDirectory + UPDATER_EXE;
end;

end.