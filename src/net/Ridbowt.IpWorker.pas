unit Ridbowt.IpWorker;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, syncobjs, Ridbowt.Config, Ridbowt.IpFetcher,
  Ridbowt.IdleDetector;

type
  // Background worker. Never touches the GUI and never waits on the main
  // thread, so shutdown cannot deadlock. The main thread polls TakePending.
  TIpWorker = class(TThread)
  private
    FLock: TCriticalSection;
    FFetcher: TIpFetcher;
    FPending: TIpGeoData;
    FHasPending: Boolean;
    FPendingForced: Boolean;
    FForceFlag: LongInt;
    FIntervalSec: Integer;
    FIdle: TIdleDetector;
    FIdleIntervalSec: Integer;
    FLastIntervalSec: Integer;

    procedure StorePending(const AData: TIpGeoData; AForced: Boolean);
    function TakeForceRequest: Boolean;
    procedure SleepInterruptible(ATotalMs: Integer);
    function CurrentIntervalSec: Integer;
    function JitteredIntervalSec(ABaseIntervalSec: Integer;
      out AJitterOffset: Integer): Integer;
  protected
    procedure Execute; override;
  public
    constructor Create(AConfig: TAppConfig; AIntervalSec: Integer);
    destructor Destroy; override;

    // Main thread: True when a fresh result was collected.
    function TakePending(out AData: TIpGeoData;
      out AForced: Boolean): Boolean;

    // Main thread: request an immediate forced refresh.
    procedure RequestForceUpdate;
  end;

implementation

uses
  Ridbowt.Logger;

const
  SLEEP_SLICE_MS   = 50;
  MIN_INTERVAL_SEC = 5;

{ TIpWorker }

constructor TIpWorker.Create(AConfig: TAppConfig; AIntervalSec: Integer);
begin
  inherited Create(True);          // suspended
  FreeOnTerminate := False;

  FLock := TCriticalSection.Create;
  FFetcher := TIpFetcher.Create(AConfig);

  if AIntervalSec < MIN_INTERVAL_SEC then
    FIntervalSec := MIN_INTERVAL_SEC
  else
    FIntervalSec := AIntervalSec;

  // Idle values are read once here, on the main thread, at creation time.
  // The worker never reads TAppConfig afterwards.
  FIdle := TIdleDetector.Create(AConfig.IdleThresholdMins > 0, AConfig.IdleThresholdMins);
  FIdleIntervalSec := AConfig.IdleIntervalMins * 60;
  if FIdleIntervalSec < MIN_INTERVAL_SEC then
    FIdleIntervalSec := MIN_INTERVAL_SEC;

  // Start from the normal interval so startup does not emit a bogus
  // "0 s -> 15 s" line; only real changes are logged.
  FLastIntervalSec := FIntervalSec;

  FHasPending := False;
  FPendingForced := False;
  FForceFlag := 0;

  Start;
end;

destructor TIpWorker.Destroy;
begin
  Terminate;
  WaitFor;
  FIdle.Free;
  FFetcher.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TIpWorker.RequestForceUpdate;
begin
  InterlockedExchange(FForceFlag, 1);
end;

function TIpWorker.TakeForceRequest: Boolean;
begin
  Result := InterlockedExchange(FForceFlag, 0) <> 0;
end;

procedure TIpWorker.StorePending(const AData: TIpGeoData;
  AForced: Boolean);
begin
  FLock.Acquire;
  try
    FPending := AData;
    FPendingForced := AForced;
    FHasPending := True;
  finally
    FLock.Release;
  end;
end;

function TIpWorker.TakePending(out AData: TIpGeoData;
  out AForced: Boolean): Boolean;
begin
  Result := False;
  FLock.Acquire;
  try
    if FHasPending then
    begin
      AData := FPending;
      AForced := FPendingForced;
      FHasPending := False;
      Result := True;
    end;
  finally
    FLock.Release;
  end;
end;

procedure TIpWorker.SleepInterruptible(ATotalMs: Integer);
var
  Elapsed: Integer;
  CheckCounter: Integer;
  WasIdle: Boolean;
begin
  Elapsed := 0;
  CheckCounter := 0;
  
  // Запоминаем, были ли мы в простое на момент засыпания
  WasIdle := (FIdle <> nil) and (FIdle.State = idsIdle);
  
  while (Elapsed < ATotalMs) and not Terminated do
  begin
    if FForceFlag <> 0 then
      Exit;
    
    // Каждые 2 секунды проверяем, не вышел ли пользователь из простоя
    Inc(CheckCounter);
    if CheckCounter >= 40 then  // 40 * 50мс = 2 секунды
    begin
      CheckCounter := 0;
      
      if WasIdle and (FIdle <> nil) then
      begin
        // Перепроверяем состояние
        if FIdle.Update = idsActive then
        begin
          LogInfo('[Network] User returned from idle, waking up');
          InterlockedExchange(FForceFlag, 1);
          Exit;  // Следующий цикл выполнит forced update
        end;
      end;
    end;
    
    Sleep(SLEEP_SLICE_MS);
    Inc(Elapsed, SLEEP_SLICE_MS);
  end;
end;

function TIpWorker.CurrentIntervalSec: Integer;
begin
  if (FIdle <> nil) and (FIdle.Update = idsIdle) then
    Result := FIdleIntervalSec
  else
    Result := FIntervalSec;

  // Called once per sleep decision. Log only when the effective interval
  // actually changes, so the log shows which interval took effect.
  if Result <> FLastIntervalSec then
  begin
    LogInfo('[Idle] poll interval: ' + IntToStr(FLastIntervalSec) +
      ' s -> ' + IntToStr(Result) + ' s');
    FLastIntervalSec := Result;
  end;
end;

function TIpWorker.JitteredIntervalSec(ABaseIntervalSec: Integer;
  out AJitterOffset: Integer): Integer;
var
  JitterRange: Integer;
begin
  JitterRange := Round(ABaseIntervalSec * 0.10);

  if JitterRange < 1 then
    JitterRange := 1;

  AJitterOffset := Random(JitterRange * 2 + 1) - JitterRange;

  Result := ABaseIntervalSec + AJitterOffset;
end;

procedure TIpWorker.Execute;
var
  Data: TIpGeoData;
  Force: Boolean;
  BaseIntervalSec: Integer;
  NextIntervalSec: Integer;
  JitterOffset: Integer;
  IsIdle: Boolean;
  JitterText: string;
begin
  Randomize;

  while not Terminated do
  begin
    Force := TakeForceRequest;

    if Force then
      LogInfo('[Network] Poll cycle: forced')
    else
      LogInfo('[Network] Poll cycle: scheduled');

    try
      Data := FFetcher.Fetch(Force);
    except
      on E: Exception do
      begin
        Data := Default(TIpGeoData);
        Data.ErrorMsg := 'worker: ' + E.Message;
      end;
    end;

    if Terminated then
      Break;

    StorePending(Data, Force);

    BaseIntervalSec := CurrentIntervalSec;
    IsIdle := (FIdle <> nil) and (FIdle.State = idsIdle);

    if Force then
    begin
      NextIntervalSec := BaseIntervalSec;
      LogInfo('[Network] Next poll interval: ' +
        IntToStr(NextIntervalSec) + ' s (after forced update, no jitter)');
    end
    else if IsIdle then
    begin
      NextIntervalSec := BaseIntervalSec;
      LogInfo('[Network] Next poll interval: ' +
        IntToStr(NextIntervalSec) + ' s (idle, no jitter)');
    end
    else
    begin
      NextIntervalSec := JitteredIntervalSec(
        BaseIntervalSec, JitterOffset);

      if JitterOffset >= 0 then
        JitterText := '+' + IntToStr(JitterOffset)
      else
        JitterText := IntToStr(JitterOffset);

      LogInfo('[Network] Next poll interval: ' +
        IntToStr(BaseIntervalSec) + ' s (jitter: ' +
        JitterText + ' s, next: ' +
        IntToStr(NextIntervalSec) + ' s)');
    end;

    SleepInterruptible(NextIntervalSec * 1000);
  end;
end;

end.