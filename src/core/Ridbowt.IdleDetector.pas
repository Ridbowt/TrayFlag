unit Ridbowt.IdleDetector;

{$mode objfpc}{$H+}

interface

type
  TIdleState = (idsActive, idsIdle);

  // Owns user-idle detection and logs active<->idle transitions.
  // Intended to be driven by a single worker thread.
  TIdleDetector = class
  private
    FEnabled: Boolean;
    FThresholdMins: Integer;
    FState: TIdleState;
    function UserIdleMinutes: Integer;
  public
    constructor Create(AEnabled: Boolean; AThresholdMins: Integer);

    // Re-evaluates the state; writes a log line on every transition.
    function Update: TIdleState;

    property State: TIdleState read FState;
  end;

implementation

uses
  SysUtils, Ridbowt.Logger;

type
  TLastInputInfo = record
    cbSize: UInt32;
    dwTime: UInt32;
  end;
  PLastInputInfo = ^TLastInputInfo;

function GetLastInputInfo(plii: PLastInputInfo): LongBool; stdcall;
  external 'user32' name 'GetLastInputInfo';

function GetTickCount64Ex: UInt64; stdcall;
  external 'kernel32' name 'GetTickCount64';

{ TIdleDetector }

constructor TIdleDetector.Create(AEnabled: Boolean; AThresholdMins: Integer);
begin
  inherited Create;
  FEnabled := AEnabled;
  FThresholdMins := AThresholdMins;

  // A non-positive threshold would mean "always idle"; treat as disabled.
  if FThresholdMins < 1 then
    FEnabled := False;

  FState := idsActive;
end;

function TIdleDetector.UserIdleMinutes: Integer;
var
  Lii: TLastInputInfo;
  NowTick: UInt64;
  ElapsedMs: Int64;
begin
  Result := 0;

  Lii.cbSize := SizeOf(Lii);
  if not GetLastInputInfo(@Lii) then
    Exit;

  NowTick := GetTickCount64Ex;

  // dwTime is a 32-bit tick count that wraps every 49.7 days:
  // compare only the low 32 bits, modulo 2^32.
  ElapsedMs := (Int64(NowTick and $FFFFFFFF) - Int64(Lii.dwTime))
    and $FFFFFFFF;

  Result := Integer(ElapsedMs div 60000);
end;

function TIdleDetector.Update: TIdleState;
var
  NewState: TIdleState;
begin
  if FEnabled and (UserIdleMinutes >= FThresholdMins) then
    NewState := idsIdle
  else
    NewState := idsActive;

  if NewState <> FState then
  begin
    FState := NewState;

    if NewState = idsIdle then
      LogInfo('[Idle] entered: no input >= ' + IntToStr(FThresholdMins) +
        ' min')
    else
      LogInfo('[Idle] left: input detected');
  end;

  Result := FState;
end;

end.