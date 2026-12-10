unit Ridbowt.SoundManager;

{$mode objfpc}{$H+}
{$POINTERMATH ON}

interface

uses
  Classes, SysUtils;

type
  TSoundType = (stNotification, stAlert);
  TVolumeLevel = (vlLow, vlMedium, vlHigh);

var
  SoundEnabled: Boolean;
  CurrentVolume: TVolumeLevel;

procedure PlaySoundEvent(ASoundType: TSoundType);
procedure InitSoundManager(const ASoundsDir: string);
procedure FreeSoundManager;

implementation

uses
  Windows, ActiveX, MMSystem, Math, ExtCtrls,
  Ridbowt.Logger, Ridbowt.Resources;

const
  CLSID_MMDeviceEnumerator: TGUID = '{BCDE0395-E52F-467C-8E3D-C4579291692E}';
  IID_IAudioClient: TGUID         = '{1CB9AD4C-DBFA-4C32-B178-C2F568A703B2}';
  IID_IAudioRenderClient: TGUID   = '{F294ACFC-3146-4483-A7BF-ADDCA7C260E2}';

  CTX_ALL = $17;
  AUDCLNT_SHAREMODE_SHARED = 0;
  FLAG_AUTOCONVERTPCM      = DWORD($80000000);
  FLAG_SRC_DEFAULT_QUALITY = DWORD($08000000);
  E_RENDER  = 0;
  E_CONSOLE = 0;

type
  { vtable order verified against audioclient.h (mingw-w64 / IDL) }
  IMMDevice = interface(IUnknown)
    ['{D666063F-1587-4E43-81F1-B948E807363F}']
    function Activate(const iid: TGUID; dwClsCtx: DWORD; pActivationParams: Pointer;
      out ppInterface: Pointer): HRESULT; stdcall;
    function OpenPropertyStore(stgmAccess: DWORD; out ppProperties: Pointer): HRESULT; stdcall;
    function GetId(out ppstrId: PWideChar): HRESULT; stdcall;
    function GetState(out pdwState: DWORD): HRESULT; stdcall;
  end;

  IMMDeviceEnumerator = interface(IUnknown)
    ['{A95664D2-9614-4F35-A746-DE8DB63617E6}']
    function EnumAudioEndpoints(dataFlow: Integer; dwStateMask: DWORD;
      out ppDevices: Pointer): HRESULT; stdcall;
    function GetDefaultAudioEndpoint(dataFlow: Integer; role: Integer;
      out ppEndpoint: IMMDevice): HRESULT; stdcall;
    function GetDevice(pwstrId: PWideChar; out ppDevice: IMMDevice): HRESULT; stdcall;
    function RegisterEndpointNotificationCallback(pClient: Pointer): HRESULT; stdcall;
    function UnregisterEndpointNotificationCallback(pClient: Pointer): HRESULT; stdcall;
  end;

  IAudioClient = interface(IUnknown)
    ['{1CB9AD4C-DBFA-4C32-B178-C2F568A703B2}']
    function Initialize(ShareMode: Integer; StreamFlags: DWORD;
      hnsBufferDuration, hnsPeriodicity: Int64; pFormat: PWaveFormatEx;
      AudioSessionGuid: PGUID): HRESULT; stdcall;
    function GetBufferSize(out pNumBufferFrames: UINT): HRESULT; stdcall;
    function GetStreamLatency(out phnsLatency: Int64): HRESULT; stdcall;
    function GetCurrentPadding(out pNumPaddingFrames: UINT): HRESULT; stdcall;
    function IsFormatSupported(ShareMode: Integer; pFormat: PWaveFormatEx;
      out ppClosestMatch: PWaveFormatEx): HRESULT; stdcall;
    function GetMixFormat(out ppDeviceFormat: PWaveFormatEx): HRESULT; stdcall;
    function GetDevicePeriod(phnsDefaultDevicePeriod, phnsMinimumDevicePeriod: PInt64): HRESULT; stdcall;
    function Start: HRESULT; stdcall;
    function Stop: HRESULT; stdcall;
    function Reset: HRESULT; stdcall;
    function SetEventHandle(eventHandle: THandle): HRESULT; stdcall;
    function GetService(const riid: TGUID; out ppv: Pointer): HRESULT; stdcall;
  end;

  IAudioRenderClient = interface(IUnknown)
    ['{F294ACFC-3146-4483-A7BF-ADDCA7C260E2}']
    function GetBuffer(NumFramesRequested: UINT; out ppData: PByte): HRESULT; stdcall;
    function ReleaseBuffer(NumFramesWritten: UINT; dwFlags: DWORD): HRESULT; stdcall;
  end;

procedure Check(hr: HRESULT; const What: string);
begin
  if hr < 0 then
    raise Exception.CreateFmt('%s (HRESULT 0x%.8x)', [What, DWORD(hr)]);
end;

type
  TWavPlayer = class
  private
    FFmt: array of Byte;
    FData: array of Byte;
    FAC: IAudioClient;
    FRC: IAudioRenderClient;
    FFrames: UINT;
    FBPF, FBits, FPos: Integer;
    FFinished, FActive: Boolean;
    function Feed(Want: UINT): Boolean;
    procedure NormalizeTo16Bit;
  public
    Volume: Single;
    procedure LoadWav(AStream: TStream);
    procedure Start;
    procedure Stop;
    function Pump: Boolean;
    property Active: Boolean read FActive;
  end;

procedure TWavPlayer.LoadWav(AStream: TStream);
var
  Raw: array of Byte;
  P, Sz: Int64;
  Tag: DWord;
begin
  if AStream = nil then
    raise Exception.Create('WAV stream is nil');

  AStream.Position := 0;
  SetLength(Raw, AStream.Size);

  if Length(Raw) > 0 then
    AStream.ReadBuffer(Raw[0], Length(Raw));

  if (Length(Raw) < 12) or (PDWord(@Raw[0])^ <> $46464952)
     or (PDWord(@Raw[8])^ <> $45564157) then
    raise Exception.Create('not a WAV file');

  SetLength(FFmt, 0);
  SetLength(FData, 0);
  P := 12;

  while P + 8 <= Length(Raw) do
  begin
    Tag := PDWord(@Raw[P])^;
    Sz := PDWord(@Raw[P + 4])^;
    Inc(P, 8);

    if Sz > Length(Raw) - P then
      Sz := Length(Raw) - P;

    if (Tag = $20746D66) and (Sz > 0) then
    begin
      SetLength(FFmt, Max(Sz, 18));
      FillChar(FFmt[0], Length(FFmt), 0);
      Move(Raw[P], FFmt[0], Sz);
    end
    else if (Tag = $61746164) and (Sz > 0) then
    begin
      SetLength(FData, Sz);
      Move(Raw[P], FData[0], Sz);
    end;

    Inc(P, Sz + (Sz and 1));
  end;

  if (Length(FFmt) = 0) or (Length(FData) = 0) then
    raise Exception.Create('WAV has no fmt or data chunk');

  if PWaveFormatEx(@FFmt[0])^.wFormatTag <> 1 then
    raise Exception.Create('unsupported WAV format (not PCM)');

  NormalizeTo16Bit;

  FBPF := PWaveFormatEx(@FFmt[0])^.nBlockAlign;
  FBits := PWaveFormatEx(@FFmt[0])^.wBitsPerSample;

  if FBPF <= 0 then
    raise Exception.Create('bad nBlockAlign');

  SetLength(FData, Length(FData) - (Length(FData) mod FBPF));
end;

// Software volume in Feed works on 16-bit samples only, so bring everything
// to 16-bit PCM here. 32-bit int and 8-bit unsigned are converted in memory.
procedure TWavPlayer.NormalizeTo16Bit;
var
  Ch, Rate, Samples, I, V: Integer;
  NewData: array of Byte;
begin
  FBits := PWaveFormatEx(@FFmt[0])^.wBitsPerSample;
  if FBits = 16 then
    Exit;

  Ch := PWaveFormatEx(@FFmt[0])^.nChannels;
  Rate := PWaveFormatEx(@FFmt[0])^.nSamplesPerSec;

  if FBits = 32 then
  begin
    Samples := Length(FData) div 4;
    SetLength(NewData, Samples * 2);
    for I := 0 to Samples - 1 do
    begin
      V := PInteger(@FData[I * 4])^ div 65536;
      PSmallInt(@NewData[I * 2])^ := SmallInt(V);
    end;
  end
  else if FBits = 8 then
  begin
    Samples := Length(FData);
    SetLength(NewData, Samples * 2);
    for I := 0 to Samples - 1 do
    begin
      V := (Integer(FData[I]) - 128) * 256;
      PSmallInt(@NewData[I * 2])^ := SmallInt(V);
    end;
  end
  else
    raise Exception.Create('unsupported PCM bit depth: ' + IntToStr(FBits));

  FData := NewData;

  SetLength(FFmt, 18);
  FillChar(FFmt[0], 18, 0);
  PWaveFormatEx(@FFmt[0])^.wFormatTag := 1;
  PWaveFormatEx(@FFmt[0])^.nChannels := Word(Ch);
  PWaveFormatEx(@FFmt[0])^.nSamplesPerSec := DWORD(Rate);
  PWaveFormatEx(@FFmt[0])^.nBlockAlign := Word(Ch * 2);
  PWaveFormatEx(@FFmt[0])^.nAvgBytesPerSec := DWORD(Rate * Ch * 2);
  PWaveFormatEx(@FFmt[0])^.wBitsPerSample := 16;
  PWaveFormatEx(@FFmt[0])^.cbSize := 0;
end;

function TWavPlayer.Feed(Want: UINT): Boolean;
var
  Dest: PByte;
  Bytes, Done, Chunk, I, X: Integer;
  S: PSmallInt;
begin
  Result := True;
  if Want = 0 then
    Exit;
  Check(FRC.GetBuffer(Want, Dest), 'GetBuffer');
  Bytes := Integer(Want) * FBPF;
  Done := 0;
  while Done < Bytes do
  begin
    if FPos >= Length(FData) then
    begin
      Result := False;
      Break;
    end;
    Chunk := Min(Bytes - Done, Length(FData) - FPos);
    Move(FData[FPos], (Dest + Done)^, Chunk);
    if FBits = 16 then
    begin
      S := PSmallInt(Dest + Done);
      for I := 0 to (Chunk div 2) - 1 do
      begin
        X := Round(S^ * Volume);
        if X > 32767 then X := 32767
        else if X < -32768 then X := -32768;
        S^ := X;
        Inc(S);
      end;
    end;
    Inc(Done, Chunk);
    Inc(FPos, Chunk);
  end;
  Check(FRC.ReleaseBuffer(Done div FBPF, 0), 'ReleaseBuffer');
end;

procedure TWavPlayer.Start;
var
  Enum: IMMDeviceEnumerator;
  Dev: IMMDevice;
  Unk: Pointer;
begin
  Stop;
  if Length(FData) = 0 then
    raise Exception.Create('WAV not loaded');
  FPos := 0;
  FFinished := False;

  Enum := nil;
  Dev := nil;
  Check(CoCreateInstance(CLSID_MMDeviceEnumerator, nil, CTX_ALL,
    IMMDeviceEnumerator, Enum), 'CoCreateInstance(MMDeviceEnumerator)');
  Check(Enum.GetDefaultAudioEndpoint(E_RENDER, E_CONSOLE, Dev),
    'GetDefaultAudioEndpoint');

  Unk := nil;
  Check(Dev.Activate(IID_IAudioClient, CTX_ALL, nil, Unk), 'Activate(IAudioClient)');
  Pointer(FAC) := Unk;

  Check(FAC.Initialize(AUDCLNT_SHAREMODE_SHARED,
    FLAG_AUTOCONVERTPCM or FLAG_SRC_DEFAULT_QUALITY,
    5000000, 0, PWaveFormatEx(@FFmt[0]), nil),
    'IAudioClient.Initialize');
  Check(FAC.GetBufferSize(FFrames), 'GetBufferSize');

  Unk := nil;
  Check(FAC.GetService(IID_IAudioRenderClient, Unk), 'GetService(RenderClient)');
  Pointer(FRC) := Unk;

  FFinished := not Feed(FFrames);
  Check(FAC.Start, 'Start');
  FActive := True;
end;

procedure TWavPlayer.Stop;
begin
  if FAC <> nil then
  begin
    FAC.Stop;
    FAC.Reset;
  end;
  FRC := nil;
  FAC := nil;
  FActive := False;
end;

function TWavPlayer.Pump: Boolean;
var
  Padding: UINT;
begin
  Result := False;
  if not FActive then
    Exit;
  Check(FAC.GetCurrentPadding(Padding), 'GetCurrentPadding');
  if FFinished then
  begin
    if Padding = 0 then
      Stop;
  end
  else
    FFinished := not Feed(FFrames - Padding);
  Result := FActive;
end;

{ ---------- manager ---------- }

var
  FSoundsDir: string;
  FPlayer: TWavPlayer;
  FTimer: TTimer;
  FCoInit: Boolean;

function GetSoundFileName(ASoundType: TSoundType): string;
begin
  case ASoundType of
    stAlert:
      case CurrentVolume of
        vlLow:    Result := 'alert_low.wav';
        vlMedium: Result := 'alert_medium.wav';
        vlHigh:   Result := 'alert_high.wav';
      end;

    stNotification:
      case CurrentVolume of
        vlLow:    Result := 'notification_low.wav';
        vlMedium: Result := 'notification_medium.wav';
        vlHigh:   Result := 'notification_high.wav';
      end;
  end;
end;

type
  TSoundHook = class
  public
    procedure Tick(Sender: TObject);
  end;

var
  FHook: TSoundHook;

procedure TSoundHook.Tick(Sender: TObject);
begin
  try
    if not FPlayer.Pump then
      FTimer.Enabled := False;
  except
    on E: Exception do
    begin
      FTimer.Enabled := False;
      FPlayer.Stop;
      LogWarn('Sound: pump error ' + E.Message);
    end;
  end;
end;

procedure PlaySoundEvent(ASoundType: TSoundType);
var
  ResourcePath: string;
  RS: TStream;
begin
  if not SoundEnabled then
  begin
    LogInfo('Sound: disabled by config');
    Exit;
  end;

  ResourcePath := 'sounds\' + GetSoundFileName(ASoundType);

  if not ResourceExists(ResourcePath) then
  begin
    LogWarn('Sound resource missing: ' + ResourcePath);
    Exit;
  end;

  RS := nil;
  try
    try
      RS := OpenResourceStream(ResourcePath);

      FTimer.Enabled := False;
      FPlayer.Stop;
      FPlayer.Volume := 1.0;
      FPlayer.LoadWav(RS);
      FPlayer.Start;
      FTimer.Enabled := True;

      LogInfo('Sound: WASAPI playing ' + ExtractFileName(ResourcePath));
    except
      on E: Exception do
      begin
        FTimer.Enabled := False;
        FPlayer.Stop;
        LogWarn('Sound: ' + E.Message);
      end;
    end;
  finally
    RS.Free;
  end;
end;

procedure InitSoundManager(const ASoundsDir: string);
begin
  FSoundsDir := IncludeTrailingPathDelimiter(ASoundsDir);
  SoundEnabled := True;
  CurrentVolume := vlMedium;

  if FPlayer = nil then
    FPlayer := TWavPlayer.Create;
  if FTimer = nil then
  begin
    FTimer := TTimer.Create(nil);
    FTimer.Interval := 20;
    FTimer.Enabled := False;
    FHook := TSoundHook.Create;
    FTimer.OnTimer := @FHook.Tick;
  end;

  CoInitialize(nil);
  FCoInit := True;
end;

procedure FreeSoundManager;
begin
  if FTimer <> nil then
  begin
    FTimer.Enabled := False;
    FTimer.Free;
    FTimer := nil;
  end;
  if FHook <> nil then
  begin
    FHook.Free;
    FHook := nil;
  end;
  if FPlayer <> nil then
  begin
    FPlayer.Stop;
    FPlayer.Free;
    FPlayer := nil;
  end;
  if FCoInit then
  begin
    CoUninitialize;
    FCoInit := False;
  end;
end;

end.
