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
function LogCommitMove(const APath: string): Boolean;
procedure LogRollbackMove(const APath, ASourcePath: string);
procedure Log(Level: TLogLevel; const Msg: string);
procedure LogSeparator;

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
  MAX_LOG_SIZE = 2 * 1024 * 1024; // 2 MB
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
  TempFile: string;
  BackupFile: string;
begin
  Result := False;

  if (FLogLock = nil) or (APath = '') then
    Exit;

  FLogLock.Acquire;
  try
    SourcePath := FLogPath;

    if SameText(SourcePath, APath) then
      Exit(True);

    if not ForceDirectories(ExtractFileDir(APath)) then
      Exit;

    TempFile := APath + '.tmp';
    BackupFile := APath + '.replace';

    // Do not interfere with files left by another operation.
    if FileExists(TempFile) or FileExists(BackupFile) then
      Exit;

    SourceStream := nil;
    DestStream := nil;

    try
      try
        // Copy the current log to a temporary file, if it exists.
        if FileExists(SourcePath) then
        begin
          SourceStream := TFileStream.Create(
            SourcePath, fmOpenRead or fmShareDenyWrite);

          DestStream := TFileStream.Create(TempFile, fmCreate);
          DestStream.CopyFrom(SourceStream, 0);

          FreeAndNil(DestStream);
          FreeAndNil(SourceStream);

          // Verify the temporary copy.
          SourceStream := TFileStream.Create(
            SourcePath, fmOpenRead or fmShareDenyWrite);
          DestStream := TFileStream.Create(
            TempFile, fmOpenRead or fmShareDenyWrite);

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

          FreeAndNil(DestStream);
          FreeAndNil(SourceStream);
        end;

        // Preserve the existing destination until the operation succeeds.
        if FileExists(APath) then
        begin
          if not RenameFile(APath, BackupFile) then
            Exit;
        end;

        // Activate the verified copy, or leave the destination without
        // a log if the current storage did not contain one.
        if FileExists(TempFile) then
        begin
          if not RenameFile(TempFile, APath) then
          begin
            if FileExists(BackupFile) then
              RenameFile(BackupFile, APath);
            Exit;
          end;
        end;

        // The destination is prepared, but the active log path
        // remains unchanged until LogCommitMove.
        Result := True;

      except
        Result := False;
      end;
    finally
      FreeAndNil(SourceStream);
      FreeAndNil(DestStream);

      if FileExists(TempFile) then
        SysUtils.DeleteFile(TempFile);

      if not Result and FileExists(BackupFile) and
         not FileExists(APath) then
        RenameFile(BackupFile, APath);
    end;

  finally
    FLogLock.Release;
  end;
end;

function LogCommitMove(const APath: string): Boolean;
var
  SourcePath: string;
  TempFile: string;
  PreparedFile: string;
  SourceStream: TFileStream;
  DestStream: TFileStream;
  SourceBuffer: array[0..8191] of Byte;
  DestBuffer: array[0..8191] of Byte;
  BytesRead: Integer;
begin
  Result := False;

  if (FLogLock = nil) or (APath = '') then
    Exit;

  FLogLock.Acquire;
  try
    SourcePath := FLogPath;

    if SameText(SourcePath, APath) then
      Exit(True);

    TempFile := APath + '.commit.tmp';
    PreparedFile := APath + '.commit.old';

    // Do not interfere with files left by another operation.
    if FileExists(TempFile) or FileExists(PreparedFile) then
      Exit;

    SourceStream := nil;
    DestStream := nil;

    try
      try
        // Refresh the destination from the latest source log.
      // FLogLock prevents new log entries during this operation.
      if FileExists(SourcePath) then
      begin
        SourceStream := TFileStream.Create(
          SourcePath, fmOpenRead or fmShareDenyWrite);
        DestStream := TFileStream.Create(TempFile, fmCreate);
        DestStream.CopyFrom(SourceStream, 0);

        FreeAndNil(DestStream);
        FreeAndNil(SourceStream);

        // Verify the refreshed copy.
        SourceStream := TFileStream.Create(
          SourcePath, fmOpenRead or fmShareDenyWrite);
        DestStream := TFileStream.Create(
          TempFile, fmOpenRead or fmShareDenyWrite);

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

        FreeAndNil(DestStream);
        FreeAndNil(SourceStream);
      end;

      // Preserve the prepared destination until the refreshed copy
      // has been successfully activated.
      if FileExists(APath) then
      begin
        if not RenameFile(APath, PreparedFile) then
          Exit;
      end;

      if FileExists(TempFile) then
      begin
        if not RenameFile(TempFile, APath) then
        begin
          if FileExists(PreparedFile) then
            RenameFile(PreparedFile, APath);
          Exit;
        end;
      end;

      // The refreshed destination is ready.
      // Switch the active path and complete the operation.
      FLogPath := APath;
      FLogSize := GetFileSize(FLogPath);
      Result := True;

      // Remove the intermediate prepared file.
      // Keep the previous destination backup until Config
      // completes the INI switch.
      try
        if FileExists(PreparedFile) then
          SysUtils.DeleteFile(PreparedFile);
      except
        // Cleanup failure must not invalidate the completed commit.
      end;

      except
        Result := False;
      end;
    finally
      // Close streams without changing the commit result.
      try
        FreeAndNil(SourceStream);
      except
      end;

      try
        FreeAndNil(DestStream);
      except
      end;

      // Remove the temporary copy.
      try
        if FileExists(TempFile) then
          SysUtils.DeleteFile(TempFile);
      except
      end;

      // Restore the prepared destination if activation did not finish.
      if not Result then
      begin
        try
          if FileExists(PreparedFile) then
          begin
            if not FileExists(APath) or SysUtils.DeleteFile(APath) then
              RenameFile(PreparedFile, APath);
          end;
        except
          // Keep the prepared file if restoration cannot be completed.
        end;
      end;
    end;
  finally
    FLogLock.Release;
  end;
end;

procedure LogRollbackMove(const APath, ASourcePath: string);
var
  BackupFile: string;
begin
  if (FLogLock = nil) or (APath = '') or (ASourcePath = '') then
    Exit;

  FLogLock.Acquire;
  try
    // Rollback is allowed while the logger still uses either path.
    if not SameText(FLogPath, ASourcePath) and
       not SameText(FLogPath, APath) then
      Exit;

    BackupFile := APath + '.replace';

    // Remove the destination copy.
    // Do not continue if removal failed.
    if FileExists(APath) then
    begin
      if not SysUtils.DeleteFile(APath) then
        Exit;
    end;

    // Restore the previous destination file, if one existed.
    if FileExists(BackupFile) then
      RenameFile(BackupFile, APath);

    // Return the logger to the original source path.
    FLogPath := ASourcePath;
    FLogSize := GetFileSize(FLogPath);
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

  FLogLock.Acquire;
  try
    if FLogPath = '' then
      Exit;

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

procedure LogSeparator;
begin
  Log(llInfo, '------------------------------------------------------------');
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