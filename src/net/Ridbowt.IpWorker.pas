unit Ridbowt.IpWorker;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, syncobjs, Ridbowt.Config, Ridbowt.IpFetcher,
  Ridbowt.IdleDetector;

type
  TIpUpdateReason = (iurScheduled, iurManualForced, iurIdleWakeup);

  // Background worker. Never touches the GUI and never waits on the main
  // thread, so shutdown cannot deadlock. The main thread polls TakePending.
  TIpWorker = class(TThread)
  private
    FLock: TCriticalSection;
    FFetcher: TIpFetcher;
    FPending: TIpGeoData;
    FHasPending: Boolean;
    FPendingReason: TIpUpdateReason;
    FForceFlag: LongInt;
    FIdleWakeFlag: LongInt;
    FIntervalSec: Integer;
    FIdle: TIdleDetector;
    FIdleIntervalSec: Integer;
    FLastIntervalSec: Integer;
    FInitialCheckPending: Boolean;

    procedure StorePending(const AData: TIpGeoData;
      AReason: TIpUpdateReason);
    function TakeForceRequest: Boolean;
    function TakeIdleWakeRequest: Boolean;
    function IsCancelled: Boolean;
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
      out AReason: TIpUpdateReason): Boolean;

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
  FFetcher.CancelCheck := @IsCancelled;

  if AIntervalSec <= 0 then
    FIntervalSec := 0
  else if AIntervalSec < MIN_INTERVAL_SEC then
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
  FPendingReason := iurScheduled;
  FForceFlag := 0;
  FIdleWakeFlag := 0;
  FInitialCheckPending := True;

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

function TIpWorker.IsCancelled: Boolean;
begin
  Result := Terminated;
end;

procedure TIpWorker.RequestForceUpdate;
begin
  InterlockedExchange(FForceFlag, 1);
end;

function TIpWorker.TakeForceRequest: Boolean;
begin
  Result := InterlockedExchange(FForceFlag, 0) <> 0;
end;

function TIpWorker.TakeIdleWakeRequest: Boolean;
begin
  Result := InterlockedExchange(FIdleWakeFlag, 0) <> 0;
end;

procedure TIpWorker.StorePending(const AData: TIpGeoData;
  AReason: TIpUpdateReason);
begin
  FLock.Acquire;
  try
    FPending := AData;
    FPendingReason := AReason;
    FHasPending := True;
  finally
    FLock.Release;
  end;
end;

function TIpWorker.TakePending(out AData: TIpGeoData;
  out AReason: TIpUpdateReason): Boolean;
begin
  Result := False;
  FLock.Acquire;
  try
    if FHasPending then
    begin
      AData := FPending;
      AReason := FPendingReason;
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
  
  // Remember whether we were idle when sleep began
  WasIdle := (FIdle <> nil) and (FIdle.State = idsIdle);
  
  while (Elapsed < ATotalMs) and not Terminated do
  begin
    if FForceFlag <> 0 then
      Exit;
    
    // Every 2 seconds, check whether the user has returned from idle
    Inc(CheckCounter);
    if CheckCounter >= 40 then  // 40 * 50ms = 2 seconds
    begin
      CheckCounter := 0;
      
      if WasIdle and (FIdle <> nil) then
      begin
        // Recheck the state
        if FIdle.Update = idsActive then
        begin
          LogInfo('[Network] User returned from idle, waking up');
          InterlockedExchange(FIdleWakeFlag, 1);
          Exit;  // The next cycle will perform a normal update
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
  Reason: TIpUpdateReason;
  BaseIntervalSec: Integer;
  NextIntervalSec: Integer;
  JitterOffset: Integer;
  IsIdle: Boolean;
  JitterText: string;
  IdleCheckCounter: Integer;
begin
  Randomize;
  IdleCheckCounter := 0;

  while not Terminated do
  begin
    // The first check always runs once, even when automatic polling is disabled.
    if FInitialCheckPending then
    begin
      FInitialCheckPending := False;
      Force := False;
      Reason := iurScheduled;
    end
    // Interval 0: wait for manual requests only after the initial check.
    // Idle detection remains active but cannot trigger network requests.
    else if FIntervalSec = 0 then
    begin
      Force := TakeForceRequest;

      if not Force then
      begin
        Inc(IdleCheckCounter);

        // Update idle state every 2 seconds.
        if IdleCheckCounter >= 40 then
        begin
          IdleCheckCounter := 0;

          if FIdle <> nil then
            FIdle.Update;
        end;

        Sleep(SLEEP_SLICE_MS);
        Continue;
      end;

      Reason := iurManualForced;
    end
    else
    begin
      Force := TakeForceRequest;

      if Force then
        Reason := iurManualForced
      else if TakeIdleWakeRequest then
        Reason := iurIdleWakeup
      else
        Reason := iurScheduled;

      Force := Reason = iurManualForced;
    end;

    if Reason <> iurManualForced then
      LogSeparator;

    case Reason of
      iurManualForced:
        LogInfo('[Network] Poll cycle: forced');

      iurIdleWakeup:
        LogInfo('[Network] Poll cycle: idle wakeup');

      iurScheduled:
        LogInfo('[Network] Poll cycle: scheduled');
    end;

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

    StorePending(Data, Reason);

    // In manual-only mode, return to waiting for another manual request.
    if FIntervalSec = 0 then
      Continue;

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