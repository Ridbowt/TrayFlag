unit Ridbowt.Resources;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

procedure InitializeResources(const AResourceDirectory: string;
  AUseEmbedded: Boolean = False);

function ResourceExists(const AResourceName: string): Boolean;

function OpenResourceStream(const AResourceName: string): TStream;

procedure ListResources(const ADirectory, AExtension: string;
  AList: TStrings);

function ExtractResourceToTempFile(const AResourceName: string): string;

procedure CleanupTemporaryResources;

implementation

uses
  {$IFDEF MSWINDOWS}
  Windows;
  {$ENDIF}

var
  GResourceDirectory: string;
  GUseEmbedded: Boolean = False;

function GetTemporaryResourceDirectory: string;
begin
  {$IFDEF MSWINDOWS}
  Result := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'RidbowtTrayFlag_' + IntToStr(GetCurrentProcessId) + PathDelim;
  {$ELSE}
  Result := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'RidbowtTrayFlag' + PathDelim;
  {$ENDIF}
end;

procedure InitializeResources(const AResourceDirectory: string;
  AUseEmbedded: Boolean);
begin
  GResourceDirectory := IncludeTrailingPathDelimiter(AResourceDirectory);
  GUseEmbedded := AUseEmbedded;
end;

function GetEmbeddedResourceName(const AResourceName: string): string;
var
  I: Integer;
  C: Byte;
  NormalizedName: string;
begin
  NormalizedName := StringReplace(
    AResourceName, '/', '\', [rfReplaceAll]
  );
  NormalizedName := UpperCase(NormalizedName);

  Result := 'R_';

  for I := 1 to Length(NormalizedName) do
  begin
    C := Ord(NormalizedName[I]);

    if ((C >= Ord('A')) and (C <= Ord('Z'))) or
       ((C >= Ord('0')) and (C <= Ord('9'))) then
      Result := Result + Chr(C)
    else
      Result := Result + '_' + IntToHex(C, 2) + '_';
  end;
end;

function LoadEmbeddedResourceIndex(AList: TStrings): Boolean;
var
  Stream: TStream;
  Lines: TStringList;
begin
  Result := False;

  if not ResourceExists('resource_index.txt') then
    Exit;

  Stream := OpenResourceStream('resource_index.txt');
  try
    Lines := TStringList.Create;
    try
      Lines.LoadFromStream(Stream);
      AList.Assign(Lines);
      Result := True;
    finally
      Lines.Free;
    end;
  finally
    Stream.Free;
  end;
end;

function ResourceExists(const AResourceName: string): Boolean;
var
  ResName: string;
begin
  if not GUseEmbedded then
    Exit(FileExists(GResourceDirectory + AResourceName));

  {$IFDEF MSWINDOWS}
  ResName := GetEmbeddedResourceName(AResourceName);
  Result := FindResource(HInstance, PChar(ResName),
    Windows.RT_RCDATA) <> 0;
  {$ELSE}
  Result := False;
  {$ENDIF}
end;

function OpenResourceStream(const AResourceName: string): TStream;
var
  ResName: string;
begin
  if not GUseEmbedded then
    Exit(TFileStream.Create(
      GResourceDirectory + AResourceName,
      fmOpenRead or fmShareDenyNone
    ));

  {$IFDEF MSWINDOWS}
  ResName := GetEmbeddedResourceName(AResourceName);
  Result := TResourceStream.Create(HInstance, PChar(ResName),
    Windows.RT_RCDATA);
  {$ELSE}
  raise Exception.Create('Embedded resources are supported only on Windows');
  {$ENDIF}
end;

procedure ListResources(const ADirectory, AExtension: string;
  AList: TStrings);
var
  SearchRec: TSearchRec;
  SearchPath: string;
  ResourceList: TStringList;
  ResourcePath: string;
  DirectoryPath: string;
  I: Integer;
begin
  if AList = nil then
    Exit;

  AList.Clear;

  DirectoryPath := IncludeTrailingPathDelimiter(
    StringReplace(ADirectory, '/', PathDelim, [rfReplaceAll])
  );

  if GUseEmbedded then
  begin
    ResourceList := TStringList.Create;
    try
      if not LoadEmbeddedResourceIndex(ResourceList) then
        Exit;

      for I := 0 to ResourceList.Count - 1 do
      begin
        ResourcePath := StringReplace(
          ResourceList[I], '/', PathDelim, [rfReplaceAll]
        );

        if (CompareText(
          ExtractFilePath(ResourcePath), DirectoryPath
        ) = 0) and
          (CompareText(
            ExtractFileExt(ResourcePath), AExtension
          ) = 0) then
          AList.Add(ExtractFileName(ResourcePath));
      end;
    finally
      ResourceList.Free;
    end;

    Exit;
  end;

  SearchPath := IncludeTrailingPathDelimiter(
    GResourceDirectory + ADirectory
  );

  if FindFirst(SearchPath + '*' + AExtension, faAnyFile, SearchRec) = 0 then
  begin
    try
      repeat
        if (SearchRec.Attr and faDirectory) = 0 then
          AList.Add(SearchRec.Name);
      until FindNext(SearchRec) <> 0;
    finally
      SysUtils.FindClose(SearchRec);
    end;
  end;
end;

function ExtractResourceToTempFile(const AResourceName: string): string;
var
  SourceStream: TStream;
  DestinationStream: TFileStream;
  TempDirectory: string;
begin
  Result := '';

  if not ResourceExists(AResourceName) then
    Exit;

  TempDirectory := GetTemporaryResourceDirectory;

  Result := TempDirectory + AResourceName;

  ForceDirectories(ExtractFileDir(Result));

  SourceStream := OpenResourceStream(AResourceName);
  try
    DestinationStream := TFileStream.Create(Result, fmCreate);
    try
      DestinationStream.CopyFrom(SourceStream, 0);
    finally
      DestinationStream.Free;
    end;
  finally
    SourceStream.Free;
  end;
end;

procedure DeleteDirectoryContents(const ADirectory: string);
var
  SearchRec: TSearchRec;
  ItemPath: string;
begin
  if FindFirst(
    IncludeTrailingPathDelimiter(ADirectory) + '*',
    faAnyFile,
    SearchRec
  ) <> 0 then
    Exit;

  try
    repeat
      if (SearchRec.Name <> '.') and (SearchRec.Name <> '..') then
      begin
        ItemPath := IncludeTrailingPathDelimiter(ADirectory) +
          SearchRec.Name;

        if (SearchRec.Attr and faDirectory) <> 0 then
        begin
          DeleteDirectoryContents(ItemPath);
          RemoveDir(ItemPath);
        end
        else
          SysUtils.DeleteFile(ItemPath);
      end;
    until FindNext(SearchRec) <> 0;
  finally
    SysUtils.FindClose(SearchRec);
  end;
end;

procedure CleanupTemporaryResources;
var
  TempDirectory: string;
begin
  TempDirectory := GetTemporaryResourceDirectory;

  if not DirectoryExists(TempDirectory) then
    Exit;

  DeleteDirectoryContents(TempDirectory);
  RemoveDir(TempDirectory);
end;

end.