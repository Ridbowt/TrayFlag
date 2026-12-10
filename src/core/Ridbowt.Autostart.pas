unit Ridbowt.Autostart;

{$mode objfpc}{$H+}

interface

// Autostart = a .lnk shortcut in the user's Startup folder (shell:startup).
// No registry, no system settings. Late-bound WScript.Shell: no hand-written
// COM vtables. Paths kept as WideString so non-ASCII profile names survive.

function AutostartEnabled: Boolean;
function SetAutostart(AEnabled: Boolean): Boolean;

implementation

uses
  SysUtils, Classes, ComObj, ActiveX, Windows,
  Ridbowt.Logger;

const
  LINK_NAME = 'Ridbowt Tray Flag.lnk';

function StartupLinkPath: WideString;
var
  Shell: OleVariant;
begin
  Shell := CreateOleObject('WScript.Shell');
  Result := WideString(Shell.SpecialFolders('Startup'));
  if (Result <> '') and (Result[Length(Result)] <> '\') then
    Result := Result + '\';
  Result := Result + LINK_NAME;
end;

function ExePathW: WideString;
var
  Buf: array[0..32767] of WideChar;
begin
  GetModuleFileNameW(0, Buf, Length(Buf));
  Result := Buf;
end;

function DirOfW(const P: WideString): WideString;
var
  I: Integer;
begin
  I := Length(P);
  while (I > 0) and (P[I] <> '\') do
    Dec(I);
  Result := Copy(P, 1, I);
end;

function AutostartEnabled: Boolean;
begin
  try
    Result := GetFileAttributesW(PWideChar(StartupLinkPath)) <> $FFFFFFFF;
  except
    on E: Exception do
    begin
      LogWarn('Autostart: query failed ' + E.Message);
      Result := False;
    end;
  end;
end;

function SetAutostart(AEnabled: Boolean): Boolean;
var
  Path, Exe: WideString;
  Shell, Link: OleVariant;
begin
  Result := False;
  CoInitialize(nil);
  try
    try
      Path := StartupLinkPath;
      if Path = '' then
        Exit;

      if not AEnabled then
      begin
        if GetFileAttributesW(PWideChar(Path)) <> $FFFFFFFF then
          DeleteFileW(PWideChar(Path));
        LogInfo('Autostart: shortcut removed');
        Result := True;
        Exit;
      end;

      Exe := ExePathW;
      Shell := CreateOleObject('WScript.Shell');
      Link := Shell.CreateShortcut(Path);
      Link.TargetPath := Exe;
      Link.WorkingDirectory := DirOfW(Exe);
      Link.Description := 'Ridbowt Tray Flag';
      Link.Save;
      LogInfo('Autostart: shortcut created');
      Result := True;
    except
      on E: Exception do
        LogWarn('Autostart: ' + E.Message);
    end;
  finally
    CoUninitialize;
  end;
end;

end.