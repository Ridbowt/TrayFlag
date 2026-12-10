unit Ridbowt.Logger;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  TLogLevel = (llDebug, llInfo, llWarn, llError);

var
  LoggerEnabled: Boolean;

procedure LogInit;
procedure LogSetPath(const APath: string);
function LogMoveToPath(const APath: string): Boolean;
procedure Log(Level: TLogLevel; const Msg: string);

procedure LogDebug(const Msg: string);
procedure LogInfo(const Msg: string);
procedure LogWarn(const Msg: string);
procedure LogError(const Msg: string);

implementation

uses
  {$IFDEF MSWINDOWS}Windows,{$ENDIF}
  SyncObjs, Ridbowt.Paths;

var
  FLogPath: string;
  FLogLock: TCriticalSection;
  FLogSize: Int64;

const
  MAX_LOG_SIZE = 10 * 1024 * 1024; // 10 MB
  LOG_FILE_NAME = 'RidbowtTrayFlag.log';

function GetThreadId: Cardinal;
begin
  {$IFDEF MSWINDOWS}
  Result := GetCurrentThreadId;
  {$ELSE}
  Result := 0;
  {$ENDIF}
end;

function LevelToStr(Level: TLogLevel): string;
begin
  case Level of
    llDebug: Result := 'DEBUG';
    llInfo:  Result := 'INFO';
    llWarn:  Result := 'WARN';
    llError: Result := 'ERROR';
  end;
end;

function GetFileSize(const Path: string): Int64;
var
  FS: TFileStream;
begin
  Result := 0;
  if not FileExists(Path) then
    Exit;
  try
    FS := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
    try
      Result := FS.Size;
    finally
      FS.Free;
    end;
  except
    Result := 0;
  end;
end;

function LogMoveToPath(const APath: string): Boolean;
var
  SourceStream: TFileStream;
  DestStream: TFileStream;
  SourceBuffer: array[0..8191] of Byte;
  DestBuffer: array[0..8191] of Byte;
  BytesRead: Integer;
  SourcePath: string;
begin
  Result := False;

  if (FLogLock = nil) or (APath = '') then
    Exit;

  FLogLock.Acquire;
  try
    SourcePath := FLogPath;

    if SameText(SourcePath, APath) then
      Exit(True);

    if FileExists(APath) then
      Exit;

    if not ForceDirectories(ExtractFileDir(APath)) then
      Exit;

    SourceStream := nil;
    DestStream := nil;

    try
      try
        if FileExists(SourcePath) then
        begin
          SourceStream := TFileStream.Create(
            SourcePath, fmOpenRead or fmShareDenyWrite);

          DestStream := TFileStream.Create(APath, fmCreate);
          DestStream.CopyFrom(SourceStream, 0);

          FreeAndNil(DestStream);
          FreeAndNil(SourceStream);

          SourceStream := TFileStream.Create(
            SourcePath, fmOpenRead or fmShareDenyWrite);
          DestStream := TFileStream.Create(
            APath, fmOpenRead or fmShareDenyWrite);

          if SourceStream.Size <> DestStream.Size then
            Exit;

          while SourceStream.Position < SourceStream.Size do
          begin
            BytesRead := SourceStream.Read(
              SourceBuffer, SizeOf(SourceBuffer));

            if BytesRead <= 0 then
              Exit;

            if DestStream.Read(DestBuffer, BytesRead) <> BytesRead then
              Exit;

            if CompareByte(SourceBuffer, DestBuffer, BytesRead) <> 0 then
              Exit;
          end;
        end
        else
        begin
          DestStream := TFileStream.Create(APath, fmCreate);
          FreeAndNil(DestStream);
        end;

        FLogPath := APath;
        FLogSize := GetFileSize(FLogPath);
        Result := True;

      except
        Result := False;
      end;
    finally
      FreeAndNil(SourceStream);
      FreeAndNil(DestStream);

      if not Result then
        SysUtils.DeleteFile(APath);
    end;

  finally
    FLogLock.Release;
  end;
end;

procedure LogInit;
begin
  if FLogLock = nil then
    FLogLock := TCriticalSection.Create;

  FLogPath := IncludeTrailingPathDelimiter(GetDataDirectory) +
    LOG_FILE_NAME;

  if FLogPath = '' then
  begin
    LoggerEnabled := False;
    Exit;
  end;

  FLogSize := GetFileSize(FLogPath);
end;

procedure LogSetPath(const APath: string);
begin
  if (FLogLock = nil) or (APath = '') then
    Exit;

  FLogLock.Acquire;
  try
    FLogPath := APath;
    FLogSize := GetFileSize(FLogPath);
  finally
    FLogLock.Release;
  end;
end;

procedure Log(Level: TLogLevel; const Msg: string);
var
  F: TextFile;
  Timestamp: string;
  ThreadId: Cardinal;
  Line: string;
  BytesWritten: Int64;
begin
  if not LoggerEnabled then
    Exit;

  if FLogPath = '' then
    Exit;

  FLogLock.Enter;
  try
    if FLogSize >= MAX_LOG_SIZE then
    begin
      if FileExists(FLogPath) then
        DeleteFile(PChar(FLogPath));
      FLogSize := 0;
    end;

    Timestamp := FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now);
    ThreadId := GetThreadId;
    Line := Format('%s [%s] [T%d] %s', [Timestamp, LevelToStr(Level), ThreadId, Msg]);

    AssignFile(F, FLogPath);
    if FileExists(FLogPath) then
      Append(F)
    else
      Rewrite(F);

    try
      WriteLn(F, Line);
    finally
      CloseFile(F);
    end;

    BytesWritten := Length(Line) + 2; // +2 for CRLF
    Inc(FLogSize, BytesWritten);
  finally
    FLogLock.Leave;
  end;
end;

procedure LogDebug(const Msg: string);
begin
  Log(llDebug, Msg);
end;

procedure LogInfo(const Msg: string);
begin
  Log(llInfo, Msg);
end;

procedure LogWarn(const Msg: string);
begin
  Log(llWarn, Msg);
end;

procedure LogError(const Msg: string);
begin
  Log(llError, Msg);
end;

initialization
  FLogLock := nil;
  FLogSize := 0;
  LoggerEnabled := False;

finalization
  if FLogLock <> nil then
    FLogLock.Free;

end.