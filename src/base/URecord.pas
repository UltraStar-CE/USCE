{* UltraStar Deluxe - Karaoke Game
 *
 * UltraStar Deluxe is the legal property of its developers, whose names
 * are too numerous to list here. Please refer to the COPYRIGHT
 * file distributed with this source distribution.
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; see the file COPYING. If not, write to
 * the Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
 * Boston, MA 02110-1301, USA.
 *
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/base/URecord.pas $
 * $Id: URecord.pas 2814 2011-04-06 23:31:15Z k-m_schindler $
 *}

unit URecord;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  Math,
  sdl2,
  SysUtils,
  UPhoneAudio,
  UPhoneTiming, URapTiming,
  UCommon,
  UMusic,
  UIni;

const
  BaseToneFreq = 440; // A4 concert pitch of 440 Hz
  NumHalftones = 49;  // C2 to C6 (1046.5023 Hz)
  ToneStringOctaveOffset = 2;
  MaxToneCandidates = 5;
  PhonePcmSampleRate = 48000;
  CaptureWindowSamples = 4096;
  CaptureHistorySamples = 2 * CaptureWindowSamples;

type
  // pitch detection algorithm (PDA)
  TPDAType = (
    PDA_AMDF,   // average magnitude difference function
    PDA_CAMDF  // circular average magnitude difference function
  );

  TFrequencyArray   = array[0..NumHalftones-1] of real;
  TDelayArray       = array[0..NumHalftones-1] of integer;
  TCorrelationArray = array[0..NumHalftones-1] of real;

  TToneCandidate = record
    ToneAbs: integer;
    Confidence: single;
    Correlation: real;
    Frequency: real;
  end;

  TCaptureBuffer = class
    private
      fVoiceStream: TAudioVoiceStream; // stream for voice passthrough
      fAnalysisBufferLock: PSDL_Mutex;
      fAudioFormat: TAudioFormatInfo;
      FLocalCaptureEndUs: int64;
      FLocalBlockUs: int64;
      FLocalSamples: integer;
      Frequencies: TFrequencyArray;
      Delays: TDelayArray;
      FractionalDelays: TFrequencyArray;
      fToneCandidates: array[0..MaxToneCandidates-1] of TToneCandidate;
      fToneCandidateCount: integer;
      PhoneGates: array of Byte;
      FPhoneOwner, FUnstampedOwner: UTF8String;
      FPhoneSamples: integer;
      FPhoneCursor: TPhoneCursor;
      FPhonePeak: integer;
      FPartialBeat: integer;
      FPartialSinceUs: Int64;
      FTimingProbe: TCaptureBuffer;
      FPreviewBeat: integer;
      FPreviewOwner: UTF8String;
      procedure ReviewOpeningBeats(PlayerIndex: integer);

      function AnalysisDecimation: integer;
      procedure CopyAnalysisWindow(var Window: array of smallint; EndIndex, Count, Factor: integer);
      function GetToneString: string; // converts a tone to its string representation;
      function GetToneCandidate(Index: integer): TToneCandidate;

      procedure BoostBuffer(Buffer: PByteArray; Size: integer);
      function AnalysisPhoneGate(Count: integer): LongInt;
      procedure ProcessNewBuffer(Buffer: PByteArray; BufferSize: integer; AllowRecording: boolean = true;
        AllowBoost: boolean = true; CaptureEndUs: int64 = 0; Gates: PByte = nil;
        const PhoneOwner: UTF8String = '');
      procedure ReportPhonePitch(const Samples: array of SmallInt; Count, Gate, PlayerIndex, Beat: integer;
        MeasurePhone, Timed: boolean; const Owner: UTF8String; const Cursor: TPhoneCursor; TargetEndUs: Int64;
        Recheck: boolean = false);

      procedure StartCapture(Format: TAudioFormatInfo);
      procedure StopCapture();

      procedure ResetToneDiagnostics;
      procedure SetFrequenciesAndDelays(SampleRate: double);
      procedure AnalyzeSamples(const Samples: array of smallint; Count: integer; SampleRate: double;
        Gain: integer = 1; Gate: LongInt = 0; MeasurePhone: boolean = false);
      function AnalysisGain: integer;
      // we call it to analyze sound by checking AMDF
      function AnalyzePitch(PDA: TPDAType; const Samples: array of smallint; Count: integer; SampleRate: double): boolean;
      // use this to check one frequency by AMDF
      function AverageMagnitudeDifference(const Samples: array of smallint; Count: integer): TCorrelationArray;
      function CircularAverageMagnitudeDifference(const Samples: array of smallint; Count: integer): TCorrelationArray;
      function ArrayIndexOfMinimum(const AValues: array of real): Integer;
      function ResolveRepeatedPeriod(const Samples: array of smallint; Count, Best: integer): integer;
      procedure UpdateToneCandidatesSimple(const Correlation: TCorrelationArray);
    public
      RapTiming: TRapTiming;
      AnalysisBuffer: array of smallint;
      AnalysisBufferSize: integer; // number of samples of BufferArray to analyze

      MonitorOnly: boolean; // level preview: no voice playback or recording

      // pitch detection
      // TODO: remove ToneValid, set Tone/ToneAbs=-1 if invalid instead
      ToneValid: boolean;    // true if Tone contains a valid value (otherwise it contains noise)
      PhoneRecoverableTone: integer;
      PhoneAboveHalfMeter: boolean;
      Tone:      integer;    // tone relative to one octave (e.g. C2=C3=C4). Range: 0-11
      ToneAbs:   integer;    // absolute (full range) tone (e.g. C2<>C3). Range: 0..NumHalftones-1
      RawToneValid: boolean;
      RawTone:      integer;
      RawToneAbs:   integer;
      LastInputTicks: QWord;
      LastInputBlockMs: double;
      LastAnalysisMicroseconds: double;
      PhoneCaptureGeneration: LongWord;
      PhoneTiming: TPhoneTiming;
      PhysicalDelayMs, PhonePriorMs, PhonePriorTrimMs: integer;
      PhonePriorKey: string;
      PitchAlgorithm: TPDAType;
      procedure ProbePhoneTiming(PlayerIndex: integer; FrameUs, OriginUs: int64);
      function RecoverPhoneWindow(PlayerIndex, Beat: integer; CenterUs, FrameUs: Int64;
        Count: integer; MeasureBoost: boolean; Preview: boolean = false): boolean;

      // methods
      constructor Create;
      destructor Destroy; override;

      procedure Clear;
      procedure ResetAnalysis;

      // use to analyze sound from buffers to get new pitch
      function LocalAnalysisRate: double;
      procedure AnalyzeBuffer; overload;
      procedure AnalyzeBuffer(MeasurePhone: boolean; PlayerIndex: integer = -1; Beat: integer = -1); overload;
      procedure AnalyzeBuffer(out WindowCenterUs: int64; MeasurePhone: boolean = false;
        PlayerIndex: integer = -1; Beat: integer = -1); overload;
      function AnalyzeLocalWindow(CenterUs: int64; Count: integer; out WaitUntilUs: int64): boolean;
      function HasLocalCapture: boolean;
      function HasUnstampedPhonePcm(const Owner: UTF8String): boolean;
      function ReadPhoneTrace(PlayerIndex, Beat: integer; CenterUs: int64; Count: integer;
        MeasureBoost: boolean; out Pitch: integer): boolean;
      function NeedsPhonePreview(PlayerIndex, Beat: integer): boolean;
      procedure PreviewPhoneWindow(PlayerIndex, Beat: integer; CenterHostUs: Int64; Count: integer; MeasurePhone: boolean);
      function AnalyzePhoneWindow(PlayerIndex: integer; CenterHostUs: Int64; WindowSamples: integer = 0;
        MeasurePhone: boolean = false; Beat: integer = -1; FrameHostUs: Int64 = 0): boolean;
      function AnalyzeOwnedChoirWindow(PlayerIndex: integer; const ExpectedOwner: UTF8String;
        CenterHostUs: Int64; out Rms, PitchClass: integer): boolean;
      // Experimental native phone input, mono S16 at 48 kHz. Main thread only.
      procedure SubmitPhonePcm(Samples: pointer; Count: integer; Gates: PByte = nil;
        const Owner: UTF8String = '');
      procedure MonitorRap(Enable: boolean);
      procedure ResetRap;
      procedure LockAnalysisBuffer();
      procedure UnlockAnalysisBuffer();

      function MaxSampleVolume: single; overload;
      function MaxSampleVolume(out Clipped: boolean): single; overload;
      property ToneString: string READ GetToneString;
      property ToneCandidateCount: integer read fToneCandidateCount;
      property ToneCandidates[Index: integer]: TToneCandidate read GetToneCandidate;
      property AudioFormat: TAudioFormatInfo READ fAudioFormat;
  end;

const
  DEFAULT_SOURCE_NAME = '[Default]';

type
  // soundcard input-devices information
  TAudioInputDevice = class
    protected
      procedure ResetCaptureAnalysis;
      procedure CheckCapture(Now: System.QWord); virtual;
    public
      CfgIndex:      integer;   // index of this device in Ini.InputDeviceConfig
      Name:          UTF8String;    // soundcard name
      CaptureSerial: UTF8String;    // display only, never a config key
      CaptureEndpoint, CaptureAttachment: UTF8String;

      AudioFormat:     TAudioFormatInfo; // capture format info (e.g. 44.1kHz SInt16 stereo)
      CaptureChannel:  array of TCaptureBuffer; // sound-buffer references used for mono or stereo channel's capture data
      ChannelName:     array of UTF8String; // optional channel names from the driver (e.g. ASIO), '' or missing if unknown
      LastError:       UTF8String; // reason of the last failed Start(), shown to the user

      destructor Destroy; override;

      procedure LinkCaptureBuffer(ChannelIndex: integer; Sound: TCaptureBuffer);
      // "2" or "2: <driver channel name>" (ChannelIndex counts from 0)
      function ChannelLabel(ChannelIndex: integer): UTF8String;

      // TODO: add Open/Close functions so Start/Stop becomes faster
      //function Open():    boolean; virtual; abstract;
      //function Close():   boolean; virtual; abstract;
      function Start():   boolean; virtual; abstract;
      function Stop():    boolean; virtual; abstract;
  end;

  TBooleanDynArray = array of boolean;

  TAudioInputProcessor = class
    private
      WarnedDevices: TStringList;
      SkippedMicKeys: array[0..UIni.IMaxPlayerCount-1] of string;
    public
      Sound:  array of TCaptureBuffer; // sound-buffers for every player
      DeviceList: array of TAudioInputDevice;

      constructor Create;
      destructor Destroy; override;

      procedure UpdateInputDeviceConfig;
      function PhysicalMicKey(Slot: integer): string;
      function MissingMicDelays(Count: integer): cardinal;
      procedure SkipMicDelays(Count: integer);
      procedure RememberPhoneDelays;

      {**
       * Validates the mic settings.
       * If a player was assigned to multiple mics a popup will be displayed
       * with the ID of the player.
       * The return value is the player number of the first player that is not
       * configured correctly or 0 if all players are correct.
       *}
      function ValidateSettings: integer;

      {**
       * Checks if players 1 to PlayerCount are configured correctly.
       * A player is configured if a device's channel is assigned to him.
       * For each player (up to PlayerCount) the state will be in PlayerState.
       * If a player's state is true the player is configured, otherwise not.
       * The return value is the player number of the first player that is not
       * configured correctly or 0 if all players are correct.
       * The PlayerState array is zero based (index 0 for player 1).
       *}
      function CheckPlayersConfig(PlayerCount: cardinal;
          var PlayerState: TBooleanDynArray): integer; overload;

      {**
       * Same as the array version but it does not output a state for each player.
       *}
      function CheckPlayersConfig(PlayerCount: cardinal): integer; overload;
      procedure CountPhysicalChannels(var Counts: array of integer);
      function ConfiguredPlayerCount(LocalCount: integer; out Slots: cardinal): integer;

      {**
       * Handle microphone input
       *}
      procedure HandleMicrophoneData(Buffer: PByteArray; Size: integer;
                                     InputDevice: TAudioInputDevice);
  end;

  TAudioInputBase = class( TInterfacedObject, IAudioInput )
    private
      Started: boolean;
      Monitoring: boolean;
    protected
      ScanMode: TAudioInputScanMode;
      SeenDeviceNames: array of UTF8String;
      LastError: UTF8String;

      procedure PrepareDeviceScan(AScanMode: TAudioInputScanMode);
      function IsDeviceAssigned(const name: UTF8String): boolean;
      function IsDeviceKnown(const name: UTF8String): boolean;
      function ShouldProbeDevice(const name: UTF8String): boolean;
      function UnifyDeviceName(const name: UTF8String; deviceIndex: integer): UTF8String;
    public
      function GetName: String;           virtual; abstract;
      function InitializeRecord(ScanMode: TAudioInputScanMode): boolean; virtual; abstract;
      function FinalizeRecord: boolean;   virtual;

      function GetBackendIds(): TAudioInputBackendIds; virtual; abstract;
      function SelectBackend(const Id: UTF8String): boolean; virtual; abstract;
      function GetLastError(): UTF8String;
      // devices the backend reported in the last scan, probed or not
      function GetFoundDeviceCount(): integer;
      function BackendKnownUnavailable(const Id: UTF8String; out Reason: UTF8String): boolean; virtual;

      function IsCapturing: boolean;
      procedure CaptureStart(PlayerCount: integer = -1; MonitorOnly: boolean = false; LocalLimit: integer = -1);
      procedure CaptureStop(MonitorOnly: boolean = false);
  end;

  TSmallIntArray = array [0..(MaxInt div SizeOf(SmallInt))-1] of SmallInt;
  PSmallIntArray = ^TSmallIntArray;

  procedure SetCalibrationOutput(const Endpoint: UTF8String);
  function AudioInputProcessor(): TAudioInputProcessor;
  function PhoneDelayKey(Slot: integer; const Owner: UTF8String): string;
  function ToneAbsToString(const ToneAbs: integer): string;
  procedure UpdatePhoneAudio(CalibrationAllowed: boolean = false);
  procedure LogAudioInputDiagnostics;
  procedure CheckLocalCaptureDevices;

implementation

uses
  md5,
  fpjson,
  UReplayPCM,
  UGraphic,
  ULanguage,
  ULog,
  UParty,
  URemoteBridgeIPC,
  URemoteInput,
  UTime,
  UNote;

var
  singleton_AudioInputProcessor : TAudioInputProcessor = nil;
  PhoneInputWasLive: array[0..UIni.IMaxPlayerCount-1] of boolean;
  PhoneInputLastSamples: array[0..UIni.IMaxPlayerCount-1] of QWord;
  PhoneCalibrationBuffers: array[0..UIni.IMaxPlayerCount-1] of TCaptureBuffer;
  LastAudioDiagnostics: QWord = 0;
  NextCaptureCheck: QWord = 0;

procedure CheckLocalCaptureDevices;
var
  Device: TAudioInputDevice;
  Now: QWord;
begin
  if not Assigned(singleton_AudioInputProcessor) then Exit;
  Now := GetTickCount64;
  if Now < NextCaptureCheck then Exit;
  NextCaptureCheck := Now + 250;
  for Device in singleton_AudioInputProcessor.DeviceList do
    Device.CheckCapture(Now);
end;

procedure LogAudioInputDiagnostics;
var I: integer;
    Capture: TCaptureBuffer;
    WindowMs: double;
begin
  if GetEnvironmentVariable('USCE_AUDIO_DIAGNOSTICS') <> '1' then Exit;
  if GetTickCount64 - LastAudioDiagnostics < 1000 then Exit;
  LastAudioDiagnostics := GetTickCount64;
  for I := 0 to High(AudioInputProcessor.Sound) do
  begin
    Capture := AudioInputProcessor.Sound[I];
    if (Capture.AudioFormat = nil) or (Capture.LastInputTicks = 0) then Continue;
    WindowMs := Capture.AnalysisBufferSize * 1000 / Capture.LocalAnalysisRate;
    Log.LogStatus(Format('player=%d rate=%.0f blockMs=%.2f windowMs=%.2f inputAgeMs=%d analysisUs=%.1f tone=%s',
      [I + 1, Capture.AudioFormat.SampleRate, Capture.LastInputBlockMs, WindowMs,
      GetTickCount64 - Capture.LastInputTicks, Capture.LastAnalysisMicroseconds, Capture.ToneString]), 'Audio timing');
  end;
  if PhoneAudio.Enabled then
    for I := 0 to Min(UIni.IMaxPlayerCount - 1, High(AudioInputProcessor.Sound)) do
      if RemoteInputProcessor.HasAssignedPlayer(I) then
        Log.LogStatus('slot=' + IntToStr(I+1) + ' ' + string(PhoneAudio.Status(I)), 'Native audio timing');
end;

procedure UpdatePhoneAudio(CalibrationAllowed: boolean);
var Samples: array[0..9599] of smallint;
    Gates: array[0..9599] of Byte;
    Count, I: integer;
    Generation: LongWord;
    Cursor: TPhoneCursor;
    Capture: TCaptureBuffer;
    Message, Owner, ExpectedOwner, CheckedOwner: UTF8String;
    NowUs: int64;
    NeedsAnalysis: boolean;
    Decision: TPreparedPitch;
    MeterEnd: Int64;
begin
  if not PhoneAudio.Enabled then Exit;
  for I := 0 to High(AudioInputProcessor.Sound) do
  begin
    Capture := AudioInputProcessor.Sound[I];
    ExpectedOwner := '';
    if Assigned(Party) then ExpectedOwner := Party.TeamSingerPhoneId(I);
    CheckedOwner := ExpectedOwner;
    // Only the owner-checked poll returns the actual capture cursor. A zero
    // cursor from an unbound poll is not evidence that the sender is legacy.
    if (CheckedOwner = '') and PhoneAudio.SupportsPitchCursor then
      CheckedOwner := RemoteInputProcessor.AssignedPlayerId(I)
    else if (CheckedOwner = '') and PhoneAudio.SupportsOwnerChecks then
      CheckedOwner := RemoteBridgeIPC.PitchDebugOwner(I);
    Count := PhoneAudio.Poll(@Samples[0], Length(Samples), I, Generation, @Gates[0], CheckedOwner, @Cursor);
    if (Count < 0) and (CheckedOwner <> ExpectedOwner) then
    begin
      // An assignment changed during polling. Preserve normal input, but
      // do not attribute any samples from the unbound read to a phone.
      CheckedOwner := '';
      Count := PhoneAudio.Poll(@Samples[0], Length(Samples), I, Generation, @Gates[0]);
    end;
    if Assigned(Party) and Party.LocalTeamSingerSlot(I) then Continue;
    Owner := RemoteInputProcessor.AssignedPlayerId(I);
    if RemoteBridgeIPC.CanRecoverPitch(I, Owner, true) and
       ((ExpectedOwner = '') or (ExpectedOwner = Owner)) then
    begin
      // Polling the native transport also services calibration and ICE.
      // Never feed an old audio FIFO into a pitch-only assignment.
      Count := 0;
      RemoteBridgeIPC.FlushPitchResults(I);
      MeterEnd := (Int64(GetTickCount64) div 40 + 1) * 40000;
      RemoteBridgeIPC.RecoverPitch(I, -129 - ((MeterEnd div 40000) mod 64),
        4096, Owner, 0, MeterEnd, false, Decision);
      if RemoteBridgeIPC.RecentPitch(I, Owner, Decision) then
      begin
        Capture.FPhonePeak := Decision.Peak;
        Capture.LastInputTicks := Decision.ReceivedAt;
        PhoneInputLastSamples[I] := Decision.ReceivedAt;
        PhoneInputWasLive[I] := true;
      end;
    end;
    if (ExpectedOwner <> '') and ((Owner <> ExpectedOwner) or (Count < 0)) then
    begin
      Capture.Clear;
      PhoneInputWasLive[I] := false;
      Continue;
    end;
    if RemoteInputProcessor.HasAssignedPlayer(I) or (Count > 0) then
      Capture.SubmitPhonePcm(nil, 0);
    if Count > 0 then
    begin
      if (Capture.PhoneCaptureGeneration <> 0) and (Generation <> 0) and
        (Capture.PhoneCaptureGeneration <> Generation) then
        Capture.ResetAnalysis;
      Capture.SubmitPhonePcm(@Samples[0], Count, @Gates[0], CheckedOwner);
      Capture.PhoneCaptureGeneration := Generation;
      Capture.FPhoneCursor := Cursor;
      // The FIFO can also belong to a phone without comparison diagnostics.
      if (CheckedOwner = Owner) and (Cursor.Epoch = 0) then Capture.FUnstampedOwner := Owner
      else Capture.FUnstampedOwner := '';
      PhoneInputLastSamples[I] := GetTickCount64;
      PhoneInputWasLive[I] := true;
    end
    else if PhoneInputWasLive[I] and (GetTickCount64 - PhoneInputLastSamples[I] > 250) then
    begin
      // The live FIFO expires before timestamped scoring. A transport gap
      // does not change the singer, capture clock or acoustic delay.
      Capture.ResetAnalysis;
      PhoneInputWasLive[I] := false;
    end;
    NowUs := int64(GetTickCount64) * 1000;
    NeedsAnalysis := PhoneAudio.Calibration.Tick(I, Owner, CalibrationAllowed,
      PhoneInputWasLive[I], NowUs, Message);
    if Message <> '' then RemoteBridgeIPC.SendJsonMessage(string(Message));
    Count := PhoneAudio.PollCalibration(@Samples[0], Length(Samples), I);
    if not NeedsAnalysis then FreeAndNil(PhoneCalibrationBuffers[I]);
    if NeedsAnalysis and (Count > 0) then
    begin
      if PhoneCalibrationBuffers[I] = nil then PhoneCalibrationBuffers[I] := TCaptureBuffer.Create;
      PhoneCalibrationBuffers[I].AnalysisBufferSize := AudioInputProcessor.Sound[I].AnalysisBufferSize;
      PhoneCalibrationBuffers[I].PitchAlgorithm := AudioInputProcessor.Sound[I].PitchAlgorithm;
      PhoneCalibrationBuffers[I].SubmitPhonePcm(@Samples[0], Count);
      PhoneCalibrationBuffers[I].AnalyzeBuffer;
      PhoneAudio.Calibration.Observe(I, int64(GetTickCount64) * 1000,
        PhoneCalibrationBuffers[I].ToneAbs, PhoneCalibrationBuffers[I].ToneValid);
    end;
  end;
end;

{ Global }

function AudioInputProcessor(): TAudioInputProcessor;
begin
  if singleton_AudioInputProcessor = nil then
    singleton_AudioInputProcessor := TAudioInputProcessor.create();

  result := singleton_AudioInputProcessor;
end;

{ TAudioInputDevice }

procedure TAudioInputDevice.CheckCapture(Now: System.QWord);
begin
end;

procedure TAudioInputDevice.ResetCaptureAnalysis;
var
  Channel: TCaptureBuffer;
begin
  for Channel in CaptureChannel do
    if Assigned(Channel) then Channel.ResetAnalysis;
end;

destructor TAudioInputDevice.Destroy;
begin
  Stop();
  CaptureChannel := nil;
  FreeAndNil(AudioFormat);
  inherited Destroy;
end;

function TAudioInputDevice.ChannelLabel(ChannelIndex: integer): UTF8String;
begin
  Result := IntToStr(ChannelIndex+1);
  if (ChannelIndex >= 0) and (ChannelIndex <= High(ChannelName)) and
     (ChannelName[ChannelIndex] <> '') then
    Result := Result + ': ' + ChannelName[ChannelIndex];
end;

procedure TAudioInputDevice.LinkCaptureBuffer(ChannelIndex: integer; Sound: TCaptureBuffer);
var
  OldSound: TCaptureBuffer;
begin
  // check bounds
  if ((ChannelIndex < 0) or (ChannelIndex > High(CaptureChannel))) then
    Exit;

  // reset previously assigned (old) capture-buffer
  OldSound := CaptureChannel[ChannelIndex];
  if (OldSound <> nil) then
  begin
    OldSound.StopCapture();
  end;

  // set audio-format of new capture-buffer
  if (Sound <> nil) then
  begin
    Sound.StartCapture(AudioFormat);
  end;

  // replace old with new buffer (Note: Sound might be nil)
  CaptureChannel[ChannelIndex] := Sound;
end;

{ TSound }

constructor TCaptureBuffer.Create;
begin
  inherited;
  PhysicalDelayMs := -1;
  PhonePriorMs := -1;
  fAnalysisBufferLock := SDL_CreateMutex();
  SetLength(AnalysisBuffer, CaptureHistorySamples);
  AnalysisBufferSize := CaptureWindowSamples;
  PitchAlgorithm := PDA_CAMDF;
  if GetEnvironmentVariable('USCE_AUDIO_DETECTOR') = 'amdf' then PitchAlgorithm := PDA_AMDF;
  // Experimental comparison for physical and phone microphones alike.
  case StrToIntDef(GetEnvironmentVariable('USCE_AUDIO_WINDOW'), CaptureWindowSamples) of
    1024: AnalysisBufferSize := 1024;
    2048: AnalysisBufferSize := 2048;
  end;
  ResetToneDiagnostics;
end;

destructor TCaptureBuffer.Destroy;
begin
  FreeAndNil(RapTiming);
  FreeAndNil(FTimingProbe);
  FreeAndNil(fVoiceStream);
  FreeAndNil(fAudioFormat);
  SDL_UnlockMutex(fAnalysisBufferLock);
  SDL_DestroyMutex(fAnalysisBufferLock);
  fAnalysisBufferLock:=nil;
  inherited;
end;

procedure TCaptureBuffer.MonitorRap(Enable: boolean);
var Previous, Next: TRapTiming;
begin
  if Enable = Assigned(RapTiming) then Exit;
  Next := nil;
  if Enable then Next := TRapTiming.Create;
  LockAnalysisBuffer;
  Previous := RapTiming;
  RapTiming := Next;
  UnlockAnalysisBuffer;
  Previous.Free;
end;

procedure TCaptureBuffer.ResetRap;
begin
  if not Assigned(RapTiming) then Exit;
  LockAnalysisBuffer;
  RapTiming.Clear;
  UnlockAnalysisBuffer;
end;

procedure TCaptureBuffer.LockAnalysisBuffer();
begin
  SDL_LockMutex(fAnalysisBufferLock);
end;

procedure TCaptureBuffer.UnlockAnalysisBuffer();
begin
  SDL_UnlockMutex(fAnalysisBufferLock);
end;

procedure TCaptureBuffer.ResetToneDiagnostics;
begin
  fToneCandidateCount := 0;
  FillChar(fToneCandidates, SizeOf(fToneCandidates), 0);
  RawToneValid := false;
  RawTone := -1;
  RawToneAbs := -1;
end;

function TCaptureBuffer.GetToneCandidate(Index: integer): TToneCandidate;
begin
  if (Index >= 0) and (Index < fToneCandidateCount) then
    Result := fToneCandidates[Index]
  else
  begin
    Result.ToneAbs := -1;
    Result.Confidence := 0;
    Result.Correlation := 0;
    Result.Frequency := 0;
  end;
end;

procedure TCaptureBuffer.Clear;
begin
  PhysicalDelayMs := -1;
  PhonePriorKey := '';
  PhonePriorMs := -1;
  PhoneTiming := Default(TPhoneTiming);
  FPartialSinceUs := 0;
  PhoneCaptureGeneration := 0;
  FPhoneCursor := Default(TPhoneCursor);
  FPreviewOwner := '';
  ResetAnalysis;
end;

procedure TCaptureBuffer.ResetAnalysis;
begin
  LockAnalysisBuffer();
  FPartialSinceUs := 0;
  FLocalCaptureEndUs := 0;
  FLocalBlockUs := 0;
  FLocalSamples := 0;
  FPhoneOwner := '';
  FUnstampedOwner := '';
  FPhoneSamples := 0;
  FPhonePeak := 0;
  SetLength(PhoneGates, 0);
  FillChar(AnalysisBuffer[0], Length(AnalysisBuffer) * SizeOf(SmallInt), 0);
  UnlockAnalysisBuffer();
  ResetToneDiagnostics;
end;

procedure TCaptureBuffer.ProcessNewBuffer(Buffer: PByteArray; BufferSize: integer; AllowRecording: boolean;
  AllowBoost: boolean; CaptureEndUs: int64; Gates: PByte; const PhoneOwner: UTF8String);
var
  BlockUs, ExpectedEndUs: int64;
  BufferOffset, HistorySize, PreviousSize: integer;
  SampleCount:  integer;
begin
  LastInputTicks := GetTickCount64;
  if (AudioFormat <> nil) and (AudioFormat.SampleRate > 0) then
    LastInputBlockMs := BufferSize * 1000 / (SizeOf(smallint) * AudioFormat.SampleRate);
  if (AudioFormat = nil) or (AudioFormat.Format <> asfS16) then Exit;

  // process BufferArray
  BufferOffset := 0;

  SampleCount := BufferSize div SizeOf(SmallInt);
  if SampleCount = 0 then Exit;

  LockAnalysisBuffer();
  try
    // Retain a complete window that straddles a callback boundary. Limit
    // growth to the maximum callback frame count representable by SDL.
    HistorySize := Min(SampleCount, High(Word)) + CaptureWindowSamples * AnalysisDecimation;
    PreviousSize := Length(AnalysisBuffer);
    if HistorySize > PreviousSize then
    begin
      SetLength(AnalysisBuffer, HistorySize);
      Move(AnalysisBuffer[0], AnalysisBuffer[HistorySize - PreviousSize],
        PreviousSize * SizeOf(smallint));
      FillChar(AnalysisBuffer[0], (HistorySize - PreviousSize) * SizeOf(smallint), 0);
    end;

    if (CaptureEndUs > 0) and (AudioFormat.SampleRate > 0) then
    begin
      BlockUs := Round(SampleCount * 1000000.0 / AudioFormat.SampleRate);
      FLocalBlockUs := BlockUs;
      ExpectedEndUs := FLocalCaptureEndUs + BlockUs;
      if (FLocalCaptureEndUs = 0) or (Abs(CaptureEndUs - ExpectedEndUs) > Max(30000, BlockUs)) then
        FLocalSamples := 0
      else
        CaptureEndUs := ExpectedEndUs + EnsureRange(CaptureEndUs - ExpectedEndUs, -1000, 1000);
      if Assigned(RapTiming) and AllowRecording and not MonitorOnly then
        RapTiming.Append(PSmallInt(Buffer), SampleCount, Round(AudioFormat.SampleRate),
          CaptureEndUs, FLocalSamples = 0);
      FLocalCaptureEndUs := CaptureEndUs;
      FLocalSamples := Min(FLocalSamples + SampleCount, Length(AnalysisBuffer));
      if AllowRecording and not MonitorOnly and (Ini.RecordMix = 1) then
        RecordMic(Self, PSmallInt(Buffer), SampleCount, Round(AudioFormat.SampleRate), CaptureEndUs);
    end;
    if SampleCount > Length(AnalysisBuffer) then
    begin
      BufferOffset := (SampleCount - Length(AnalysisBuffer)) * SizeOf(smallint);
      SampleCount := Length(AnalysisBuffer);
    end;
    // Keep enough history to retrieve a full window from before the last callback.
    if SampleCount < Length(AnalysisBuffer) then
      Move(AnalysisBuffer[SampleCount], AnalysisBuffer[0],
        (Length(AnalysisBuffer) - SampleCount) * SizeOf(SmallInt));

    // copy new samples to analysis buffer
    Move(Buffer[BufferOffset], AnalysisBuffer[Length(AnalysisBuffer)-SampleCount],
         SampleCount * SizeOf(SmallInt));
    // The live FIFO can still contain a previous source at a slot change.
    // Only report windows made entirely of one phone's samples.
    if (PhoneOwner = '') or (FPhoneOwner <> PhoneOwner) then FPhoneSamples := 0;
    FPhoneOwner := PhoneOwner;
    if PhoneOwner <> '' then FPhoneSamples := Min(CaptureWindowSamples, FPhoneSamples + SampleCount);
    if Gates = nil then
      SetLength(PhoneGates, 0)
    else
    begin
      SetLength(PhoneGates, Length(AnalysisBuffer));
      if SampleCount < Length(PhoneGates) then
        Move(PhoneGates[SampleCount], PhoneGates[0], Length(PhoneGates) - SampleCount);
      Move(PByteArray(Gates)^[BufferOffset div SizeOf(SmallInt)],
        PhoneGates[Length(PhoneGates) - SampleCount], SampleCount);
    end;

  finally
    UnlockAnalysisBuffer();
  end;

  // Keep unmodified PCM for pitch analysis.
  if MonitorOnly then Exit;
  if AllowBoost and Assigned(fVoiceStream) then
    BoostBuffer(Buffer, BufferSize);
  if Assigned(fVoiceStream) then fVoiceStream.WriteData(Buffer, BufferSize);
end;

function TCaptureBuffer.AnalysisGain: integer;
begin
  Result := 1;
  if (FLocalCaptureEndUs > 0) and (Ini.MicBoost in [0..3]) then
    Result := 1 shl Ini.MicBoost;
end;

function TCaptureBuffer.HasUnstampedPhonePcm(const Owner: UTF8String): boolean;
begin
  Result := (Owner <> '') and (FUnstampedOwner = Owner);
end;

function TCaptureBuffer.HasLocalCapture: boolean;
begin
  LockAnalysisBuffer;
  try
    Result := FLocalCaptureEndUs > 0;
  finally
    UnlockAnalysisBuffer;
  end;
end;

procedure TCaptureBuffer.AnalyzeBuffer;
begin
  AnalyzeBuffer(false);
end;

procedure TCaptureBuffer.AnalyzeBuffer(MeasurePhone: boolean; PlayerIndex, Beat: integer);
var Unused: int64;
begin
  AnalyzeBuffer(Unused, MeasurePhone, PlayerIndex, Beat);
end;

function TCaptureBuffer.AnalysisPhoneGate(Count: integer): LongInt;
var I: integer;
    Unknown: boolean;
begin
  if Length(PhoneGates) < Count then Exit(PhoneGateUnknown);
  Result := PhoneGateBelow;
  Unknown := false;
  for I := Length(PhoneGates) - Count to High(PhoneGates) do
    case PhoneGates[I] of
      PhoneGateAbove: Exit(PhoneGateAbove);
      PhoneGateRecoverable: Result := PhoneGateRecoverable;
      PhoneGateUnknown: Unknown := true;
    end;
  if Unknown then Result := PhoneGateUnknown;
end;

// Capture history and its timestamps stay at the device rate. Only the
// selected pitch window is averaged, so the calibrated center stays fixed.
function TCaptureBuffer.AnalysisDecimation: integer;
begin
  Result := 1;
  if Assigned(AudioFormat) then
    Result := Max(1, Trunc(AudioFormat.SampleRate / 44100));
end;

function TCaptureBuffer.LocalAnalysisRate: double;
begin
  Result := 0;
  if Assigned(AudioFormat) then
    Result := AudioFormat.SampleRate / AnalysisDecimation;
end;

procedure TCaptureBuffer.CopyAnalysisWindow(var Window: array of smallint;
  EndIndex, Count, Factor: integer);
var
  InputIndex, OutputIndex, Offset, Sum: integer;
begin
  InputIndex := EndIndex - Count * Factor;
  OutputIndex := Length(Window) - Count;
  if Factor = 1 then
  begin
    Move(AnalysisBuffer[InputIndex], Window[OutputIndex], Count * SizeOf(smallint));
    Exit;
  end;
  while OutputIndex < Length(Window) do
  begin
    Sum := 0;
    for Offset := 0 to Factor - 1 do
      Inc(Sum, AnalysisBuffer[InputIndex + Offset]);
    Window[OutputIndex] := Sum div Factor;
    Inc(OutputIndex);
    Inc(InputIndex, Factor);
  end;
end;

procedure TCaptureBuffer.AnalyzeBuffer(out WindowCenterUs: int64; MeasurePhone: boolean;
  PlayerIndex, Beat: integer);
var
  Window: array[0..CaptureWindowSamples-1] of smallint;
  Factor, Count, Gain: integer;
  Gate: LongInt;
  Rate: double;
  Owner: UTF8String;
begin
  WindowCenterUs := 0;
  Owner := '';
  if (AnalysisBufferSize <> 512) and (AnalysisBufferSize <> 1024) and
    (AnalysisBufferSize <> 2048) and (AnalysisBufferSize <> CaptureWindowSamples) then
    AnalysisBufferSize := CaptureWindowSamples;
  LockAnalysisBuffer;
  try
    Factor := AnalysisDecimation;
    Rate := LocalAnalysisRate;
    Count := AnalysisBufferSize;
    Gain := AnalysisGain;
    Gate := PhoneGateUnknown;
    if (Rate <= 0) or (Count * Factor > Length(AnalysisBuffer)) then
      Rate := 0
    else
    begin
      if FLocalSamples >= Count * Factor then
        WindowCenterUs := FLocalCaptureEndUs - Round(Count * 500000.0 / Rate);
      CopyAnalysisWindow(Window, Length(AnalysisBuffer), Count, Factor);
      Gate := AnalysisPhoneGate(Count * Factor);
      if (Beat >= 0) and (FPhoneSamples >= Count) and (FLocalCaptureEndUs = 0) and
         (Rate = PhonePcmSampleRate) and (Factor = 1) then Owner := FPhoneOwner;
    end;
  finally
    UnlockAnalysisBuffer;
  end;
  AnalyzeSamples(Window, Count, Rate, Gain, Gate, MeasurePhone);
  if Owner <> '' then ReportPhonePitch(Window, Count, Gate, PlayerIndex, Beat, MeasurePhone, false, Owner, FPhoneCursor, 0);
end;

function TCaptureBuffer.AnalyzeLocalWindow(CenterUs: int64; Count: integer; out WaitUntilUs: int64): boolean;
var
  Window: array[0..4095] of smallint;
  Rate, CaptureRate: double;
  EndIndex, Gain, Factor, RawCount: integer;
begin
  Result := false;
  WaitUntilUs := 0;
  LockAnalysisBuffer;
  try
    if (AudioFormat = nil) or (FLocalCaptureEndUs = 0) then Exit;
    CaptureRate := AudioFormat.SampleRate;
    Factor := AnalysisDecimation;
    Rate := CaptureRate / Factor;
    RawCount := Count * Factor;
    if (Rate <= 0) or (Count < 1) or (Count > Length(Window)) then Exit;
    EndIndex := Length(AnalysisBuffer) - Round((FLocalCaptureEndUs - CenterUs) * CaptureRate / 1000000.0) + RawCount div 2;
    if EndIndex - RawCount < Length(AnalysisBuffer) - FLocalSamples then Exit;
    if EndIndex > Length(AnalysisBuffer) then
    begin
      // The window's end can fall just after a callback and wait a full
      // block for the next one. Allow 10 ms extra for callback scheduling.
      WaitUntilUs := CenterUs + Max(int64(90000), FLocalBlockUs + Ceil((Count div 2) * 1000000.0 / Rate) + 10000);
      Exit;
    end;
    CopyAnalysisWindow(Window, EndIndex, Count, Factor);
    Gain := AnalysisGain;
  finally
    UnlockAnalysisBuffer;
  end;
  AnalyzeSamples(Window, Count, Rate, Gain);
  Result := true;
end;

procedure TCaptureBuffer.AnalyzeSamples(const Samples: array of smallint; Count: integer; SampleRate: double;
  Gain: integer; Gate: LongInt; MeasurePhone: boolean);
var
  StartedCounter: UInt64;
  MaxSample, SampleIndex: integer;
  MaxVolume: single;

  function RecoverablePitchIsPeriodic: boolean;
  var Lag, I, Magnitude, Difference: integer;
  begin
    Lag := Delays[ToneAbs];
    if (Lag <= 0) or (Lag >= Count) then Exit(false);
    Magnitude := 0;
    Difference := 0;
    for I := Length(Samples) - Count + Lag to High(Samples) do
    begin
      Inc(Magnitude, Abs(integer(Samples[I])) + Abs(integer(Samples[I - Lag])));
      Inc(Difference, Abs(integer(Samples[I]) - integer(Samples[I - Lag])));
    end;
    Result := (Magnitude > 0) and (Difference * 3 < Magnitude);
  end;
begin
  StartedCounter := SDL_GetPerformanceCounter;
  ToneValid := false;
  ToneAbs := -1;
  Tone := -1;
  ResetToneDiagnostics;
  PhoneRecoverableTone := -1;
  PhoneAboveHalfMeter := false;

  if SampleRate > 0 then
  begin
    MaxSample := 0;
    for SampleIndex := Length(Samples) - Count to High(Samples) do
      MaxSample := Max(MaxSample, Abs(integer(Samples[SampleIndex])));
    MaxVolume := MaxSample * Gain / -Low(SmallInt);
    PhoneAboveHalfMeter := MeasurePhone and (MaxVolume > 0.5);
    if (MaxSample > 0) and ((Gate = PhoneGateAbove) or
       ((Gate = PhoneGateUnknown) and (MaxVolume >= IThresholdVals[Ini.ThresholdIndex]))) then
      ToneValid := AnalyzePitch(PitchAlgorithm, Samples, Count, SampleRate)
    else if MeasurePhone and (Gate = PhoneGateRecoverable) then
    begin
      // The phone identified a window that boost could admit. Check the
      // pitch for feedback, while leaving the actual score gated off.
      if AnalyzePitch(PitchAlgorithm, Samples, Count, SampleRate) and RecoverablePitchIsPeriodic then
        PhoneRecoverableTone := Tone;
      Tone := -1;
      ToneAbs := -1;
      ResetToneDiagnostics;
    end;
  end;

  LastAnalysisMicroseconds := (SDL_GetPerformanceCounter - StartedCounter) * 1000000.0 / SDL_GetPerformanceFrequency;
end;

procedure TCaptureBuffer.ReportPhonePitch(const Samples: array of SmallInt; Count, Gate, PlayerIndex, Beat: integer;
  MeasurePhone, Timed: boolean; const Owner: UTF8String; const Cursor: TPhoneCursor; TargetEndUs: Int64;
  Recheck: boolean);
var I, Peak: integer;
    Sample, Hash, Tail: QWord;
    Data: TJSONObject;
begin
  if (PitchAlgorithm <> PDA_CAMDF) or ((Count <> 2048) and (Count <> 4096)) or
     (Owner = '') or (RemoteBridgeIPC.PitchDebugOwner(PlayerIndex) <> Owner) then Exit;
  // Match the exact S16 window on the phone without sending samples back.
  Hash := 0;
  Tail := 0;
  Peak := 0;
  for I := Length(Samples) - Count to High(Samples) do
  begin
    Sample := integer(Samples[I]) and $ffff;
    Hash := (Hash * 31 + Sample) and $ffffffff;
    Tail := (Tail * 65599 + Sample) and $ffffffff;
    Peak := Max(Peak, Abs(integer(Samples[I])));
  end;
  Data := TJSONObject.Create(['count', Count, 'gate', Gate,
    'threshold', IThresholdVals[Ini.ThresholdIndex], 'measureBoost', MeasurePhone,
    'valid', ToneValid, 'toneAbs', ToneAbs, 'recoverableTone', PhoneRecoverableTone,
    'aboveHalf', PhoneAboveHalfMeter, 'peak', Peak, 'hash', Int64(Hash), 'tail', Int64(Tail),
    'beat', Beat, 'timed', Timed]);
  try
    if Timed then Data.Add('targetEndUs', TargetEndUs);
    if Recheck then Data.Add('recheck', true);
    if Timed and PhoneTiming.Ready and (PhoneTiming.Owner = Owner) and
       (Cursor.Epoch = PhoneTiming.Epoch) then
      Data.Add('alignment', TJSONObject.Create(['base', PhoneTiming.BaseMs,
        'shift', PhoneTiming.ShiftMs, 'limit', PhoneTiming.LimitMs,
        'wait', PhoneTiming.WaitMs, 'phrases', PhoneTiming.Phrases,
        'confidence', PhoneTiming.Confidence, 'reviewed', PhoneTiming.ReviewedBeats]));
    if Cursor.Epoch <> 0 then
    begin
      Data.Add('captureEpoch', Int64(Cursor.Epoch));
      Data.Add('endSample', Int64(Cursor.EndSample));
      if Timed then Data.Add('snapped', Cursor.Flags <> 0)
      else Data.Add('missingPackets', Int64(Cursor.Flags and $1ff));
    end;
    RemoteBridgeIPC.SendPitchResult(PlayerIndex, Owner, Data);
  finally Data.Free; end;
end;

procedure TCaptureBuffer.ReviewOpeningBeats(PlayerIndex: integer);
var
  Decision: TPreparedPitch;
  Pitch: integer;
  I, Distance: integer;
  Window: array[0..4095] of SmallInt;
  Cursor: TPhoneCursor;
  Gate: LongInt;
  EndUs: int64;
begin
  // One common offset for all provisional beats. Never choose between
  // several pitches by score. Missing or expired windows keep their score.
  with PhoneTiming do
    for I := 0 to Pending - 1 do
      with Opening[I] do
      begin
        if Reviewed or (Count < 1) or (Count > Length(Window)) then Continue;
        EndUs := CenterUs + ShiftMs * 1000 + Round(Count * 500000.0 / PhonePcmSampleRate);
        Pitch := -1;
        if RemoteBridgeIPC.CanRecoverPitch(PlayerIndex, Owner, true) then
        begin
          if not RemoteBridgeIPC.RecoverPitch(PlayerIndex, Beat, Count, Owner, Epoch,
            EndUs, false, Decision, I) then Continue;
          if Decision.Valid then Pitch := Decision.Tone mod 12;
        end
        else
        begin
          if not PhoneAudio.ReadCaptureWindow(PlayerIndex, EndUs,
            @Window[Length(Window)-Count], Count, Gate, Owner, @Cursor) or
            (Cursor.Epoch <> Epoch) then Continue;
          if FTimingProbe = nil then FTimingProbe := TCaptureBuffer.Create;
          FTimingProbe.AnalyzeSamples(Window, Count, PhonePcmSampleRate, 1, Gate);
          if FTimingProbe.ToneValid then Pitch := FTimingProbe.Tone;
          FTimingProbe.ReportPhonePitch(Window, Count, Gate, PlayerIndex, Beat,
            false, true, Owner, Cursor, EndUs, true);
        end;
        Distance := Abs((Pitch - Target) mod 12);
        if (Pitch < 0) or (Min(Distance, 12-Distance) > Tolerance) then Points := 0;
        Reviewed := true;
        Inc(ReviewedBeats);
      end;
end;

procedure TCaptureBuffer.ProbePhoneTiming(PlayerIndex: integer; FrameUs, OriginUs: int64);
const
  StepUs = ProbeStepUs;
  HalfUs = 21333;
  CaptureWaitUs = PhoneCaptureDeadlineMarginMs * 1000;
var
  Window: array[0..2047] of SmallInt;
  Gate: LongInt;
  Cursor: TPhoneCursor;
  CenterUs, RequestUs, WaitUs: int64;
  Pitch, Attempt: integer;
  Primary: boolean;
  Decision: TPreparedPitch;
  function PhoneProbe(TimeUs: Int64): boolean;
  begin
    Result := RemoteBridgeIPC.RecoverPitch(PlayerIndex, -1 - ((TimeUs div StepUs) mod 128),
      Length(Window), PhoneTiming.Owner, 0, TimeUs + HalfUs, false, Decision);
  end;
begin
  // Bounded catch-up on the timestamp history. Neither poll the FIFO nor
  // overwrite the scoring detector while waiting for an upcoming beat.
  with PhoneTiming do
  begin
    if (Owner = '') or (FrameUs <= 0) then Exit;
    Primary := RemoteBridgeIPC.CanRecoverPitch(PlayerIndex, Owner, true);
    if Primary and RemoteBridgeIPC.RecentPitch(PlayerIndex, Owner, Decision, 0, PhoneRecoveryDeadlineMs) then
    begin
      if (Epoch <> 0) and (Epoch <> Decision.Epoch) then
      begin
        PhoneTiming := Default(TPhoneTiming);
        Exit;
      end;
      Epoch := Decision.Epoch;
      LastGoodUs := FrameUs;
    end;
    if Primary then WaitUs := PhoneRecoveryDeadlineMs * 1000
    else WaitUs := CaptureWaitUs;
    RequestUs := PlanProbes(FrameUs, OriginUs, WaitUs);
    if Primary then
      for Attempt := 0 to 5 do
        if NeedsPitch((RequestUs + Attempt*StepUs - OriginUs) div 1000 - BaseMs) then
          PhoneProbe(RequestUs + Attempt*StepUs);
    for Attempt := 1 to 3 do
    begin
      CenterUs := NextProbeUs;
      if CenterUs + HalfUs > FrameUs then Break;
      if Primary then
      begin
        if not NeedsPitch((CenterUs - OriginUs) div 1000 - BaseMs) then
        begin
          Observe((CenterUs - OriginUs) div 1000 - BaseMs, -1);
          Inc(NextProbeUs, StepUs);
          Continue;
        end;
        if not PhoneProbe(CenterUs) then
        begin
          if FrameUs - CenterUs < WaitUs then Break;
          Inc(NextProbeUs, StepUs);
          Continue;
        end;
        Inc(NextProbeUs, StepUs);
        if (Epoch <> 0) and (Epoch <> Decision.Epoch) then Continue;
        Epoch := Decision.Epoch;
        LastGoodUs := FrameUs;
        Pitch := -1;
        if Decision.Valid then Pitch := Decision.Tone mod 12;
        Observe((CenterUs - OriginUs) div 1000 - BaseMs, Pitch);
        Continue;
      end;
      if not PhoneAudio.ReadCaptureWindow(PlayerIndex, CenterUs + HalfUs,
        @Window[0], Length(Window), Gate, Owner, @Cursor) or (Cursor.Epoch = 0) or
        (Cursor.Flags <> 0) then
      begin
        if FrameUs - CenterUs < CaptureWaitUs then Break;
        Inc(NextProbeUs, StepUs);
        Continue;
      end;
      if (Epoch <> 0) and (Epoch <> Cursor.Epoch) then
      begin
        PhoneTiming := Default(TPhoneTiming);
        Exit;
      end;
      Epoch := Cursor.Epoch;
      LastGoodUs := FrameUs;
      Inc(NextProbeUs, StepUs);
      if not NeedsPitch((CenterUs - OriginUs) div 1000 - BaseMs) then
      begin
        Observe((CenterUs - OriginUs) div 1000 - BaseMs, -1);
        Continue;
      end;
      if FTimingProbe = nil then FTimingProbe := TCaptureBuffer.Create;
      FTimingProbe.AnalyzeSamples(Window, Length(Window), PhonePcmSampleRate, 1, Gate);
      Pitch := -1;
      if FTimingProbe.ToneValid then Pitch := FTimingProbe.Tone;
      Observe((CenterUs - OriginUs) div 1000 - BaseMs, Pitch);
    end;
    // A positive correction may need audio that is still in flight on
    // the frame when the first estimate locks. Retry only unread windows.
    if (Confidence >= 85) and (ShiftMs <> 0) and (Pending > ReviewedBeats) then
      ReviewOpeningBeats(PlayerIndex);
    if Ready and (FrameUs - LastGoodUs > PhoneRecoveryDeadlineMs * 1000) then
      PhoneTiming := Default(TPhoneTiming);
  end;
end;

// A display-only read must not consume FIFO samples, change the scoring
// detector, send a second comparison or contribute calibration evidence.
function TCaptureBuffer.ReadPhoneTrace(PlayerIndex, Beat: integer; CenterUs: int64; Count: integer;
  MeasureBoost: boolean; out Pitch: integer): boolean;
var
  Decision: TPreparedPitch;
  Window: array[0..CaptureWindowSamples-1] of SmallInt;
  Cursor: TPhoneCursor;
  Gate: LongInt;
begin
  Result := false;
  Pitch := -1;
  if RemoteBridgeIPC.CanRecoverPitch(PlayerIndex, PhoneTiming.Owner, true) then
  begin
    Result := PhoneTiming.Ready and RemoteBridgeIPC.RecoverPitch(PlayerIndex, Beat, Count,
      PhoneTiming.Owner, PhoneTiming.Epoch, CenterUs + Round(Count * 500000.0 / PhonePcmSampleRate),
      MeasureBoost, Decision);
    if Result and Decision.Valid then Pitch := Decision.Tone mod 12;
    Exit;
  end;
  if not PhoneTiming.Ready or (Count < 1) or (Count > Length(Window)) or
     not PhoneAudio.ReadCaptureWindow(PlayerIndex, CenterUs + Round(Count * 500000.0 / PhonePcmSampleRate),
       @Window[Length(Window)-Count], Count, Gate, PhoneTiming.Owner, @Cursor) or
     (Cursor.Epoch <> PhoneTiming.Epoch) or (Cursor.Flags <> 0) then Exit;
  if FTimingProbe = nil then FTimingProbe := TCaptureBuffer.Create;
  FTimingProbe.AnalyzeSamples(Window, Count, PhonePcmSampleRate, 1, Gate);
  if FTimingProbe.ToneValid then Pitch := FTimingProbe.Tone;
  Result := true;
end;

function TCaptureBuffer.NeedsPhonePreview(PlayerIndex, Beat: integer): boolean;
var Owner: UTF8String;
begin
  Owner := RemoteBridgeIPC.PitchDebugOwner(PlayerIndex);
  Result := (Owner <> '') and ((FPreviewBeat <> Beat) or (FPreviewOwner <> Owner));
end;

procedure TCaptureBuffer.PreviewPhoneWindow(PlayerIndex, Beat: integer; CenterHostUs: Int64;
  Count: integer; MeasurePhone: boolean);
var Data: TJSONObject;
begin
  FPreviewOwner := RemoteBridgeIPC.PitchDebugOwner(PlayerIndex);
  if FPreviewOwner = '' then Exit;
  FPreviewBeat := Beat;
  Data := TJSONObject.Create(['beat', Beat, 'count', Count, 'measureBoost', MeasurePhone,
    'threshold', IThresholdVals[Ini.ThresholdIndex],
    'targetEndUs', CenterHostUs + Round(Count * 500000.0 / PhonePcmSampleRate)]);
  try
    // If the optional queue is busy, try again on the next game frame.
    if not RemoteBridgeIPC.SendPitchResult(PlayerIndex, FPreviewOwner, Data, true) then
      FPreviewOwner := '';
  finally Data.Free; end;
end;

function TCaptureBuffer.RecoverPhoneWindow(PlayerIndex, Beat: integer; CenterUs, FrameUs: Int64;
  Count: integer; MeasureBoost, Preview: boolean): boolean;
var
  EndUs: Int64;
  Decision: TPreparedPitch;
begin
  Result := false;
  if not PhoneTiming.Ready or
     ((Count <> 2048) and (Count <> 4096)) then Exit;
  EndUs := CenterUs + Round(Count * 500000.0 / PhonePcmSampleRate);
  // Only comparison sessions wait for the reference PCM.
  if ((FrameUs < EndUs + 100000) and not RemoteBridgeIPC.CanRecoverPitch(PlayerIndex, PhoneTiming.Owner, true)) or
     not RemoteBridgeIPC.RecoverPitch(PlayerIndex, Beat, Count, PhoneTiming.Owner,
       PhoneTiming.Epoch, EndUs, MeasureBoost, Decision) or Preview then Exit;
  ResetToneDiagnostics;
  ToneValid := Decision.Valid;
  ToneAbs := Decision.Tone;
  Tone := ToneAbs mod 12;
  RawToneValid := ToneValid;
  RawToneAbs := ToneAbs;
  RawTone := Tone;
  PhoneRecoverableTone := Decision.Recoverable;
  PhoneAboveHalfMeter := Decision.AboveHalf;
  Result := true;
end;

function TCaptureBuffer.AnalyzePhoneWindow(PlayerIndex: integer; CenterHostUs: Int64; WindowSamples: integer;
  MeasurePhone: boolean; Beat: integer; FrameHostUs: Int64): boolean;
const
  // Give an incomplete window three 10 ms packets to fill on early polls.
  RecoveryGraceUs = 30000;
var Window: array[0..4095] of SmallInt;
    Count: integer;
    Gate: LongInt;
    ExpectedOwner, DebugOwner: UTF8String;
    Cursor: TPhoneCursor;
    EndUs: Int64;
    Partial: boolean;
    function ReadWindow: boolean;
    begin
      EndUs := CenterHostUs + Round(Count * 500000.0 / PhonePcmSampleRate);
      if (DebugOwner <> '') and (ExpectedOwner = '') then
        if PhoneAudio.ReadCaptureWindow(PlayerIndex, EndUs,
          @Window[Length(Window) - Count], Count, Gate, DebugOwner, @Cursor) then Exit(true);
      Result := PhoneAudio.ReadCaptureWindow(PlayerIndex, EndUs,
        @Window[Length(Window) - Count], Count, Gate, ExpectedOwner, @Cursor);
      if Result and (ExpectedOwner <> DebugOwner) then DebugOwner := '';
    end;
    function WaitForWindow: boolean;
    begin
      Result := (FrameHostUs > 0) and (FrameHostUs < EndUs + RecoveryGraceUs);
    end;
begin
  Result := false;
  ExpectedOwner := '';
  if Assigned(Party) then ExpectedOwner := Party.TeamSingerPhoneId(PlayerIndex);
  if (Beat >= 0) and (PhoneTiming.Owner <> '') then
  begin
    if (ExpectedOwner <> '') and (ExpectedOwner <> PhoneTiming.Owner) then Exit;
    ExpectedOwner := PhoneTiming.Owner;
    if RemoteBridgeIPC.CanRecoverPitch(PlayerIndex, ExpectedOwner, true) then Exit;
  end;
  if (ExpectedOwner <> '') and
     (RemoteInputProcessor.AssignedPlayerId(PlayerIndex) <> ExpectedOwner) then Exit;
  Count := WindowSamples;
  if Count = 0 then Count := AnalysisBufferSize;
  if (Count < 1) or (Count > Length(Window)) then Exit;
  DebugOwner := '';
  if (Beat >= 0) and PhoneAudio.SupportsOwnerChecks then
    DebugOwner := RemoteBridgeIPC.PitchDebugOwner(PlayerIndex);
  Partial := false;
  if not ReadWindow then
  begin
    // The short window ends 21 ms earlier. Do not mistake pending audio for
    // packet loss. At the scoring deadline FrameHostUs is zero, so recovery
    // remains immediate even if the stream stopped.
    if ((Beat < 0) and WaitForWindow) or (Count <> Length(Window)) then Exit;
    Count := Length(Window) div 2;
    if not ReadWindow then Exit;
    Partial := true;
  end;
  // A snapped end is not the sample requested from the phone. For scoring,
  // wait for the next packet to bracket it, or recover at the deadline.
  if (Cursor.Flags <> 0) and
     (((Beat >= 0) and (FrameHostUs > 0)) or WaitForWindow) then Exit;
  if (Beat >= 0) and PhoneTiming.Ready and (PhoneTiming.Epoch <> Cursor.Epoch) then Exit;
  // On a slow connection even the short window can be late. Give the
  // remaining packets time from the first partial read, not capture time.
  if (Beat >= 0) and (FrameHostUs > 0) and Partial then
  begin
    if (FPartialSinceUs = 0) or (FPartialBeat <> Beat) then
    begin
      FPartialSinceUs := FrameHostUs;
      FPartialBeat := Beat;
    end;
    if WaitForWindow or (FrameHostUs - FPartialSinceUs < RecoveryGraceUs) then Exit;
  end;
  FPartialSinceUs := 0;
  AnalyzeSamples(Window, Count, PhonePcmSampleRate, 1, Gate, MeasurePhone);
  if DebugOwner <> '' then ReportPhonePitch(Window, Count, Gate, PlayerIndex, Beat, MeasurePhone, true, DebugOwner, Cursor, EndUs);
  Result := true;
end;

function TCaptureBuffer.AnalyzeOwnedChoirWindow(PlayerIndex: integer; const ExpectedOwner: UTF8String;
  CenterHostUs: Int64; out Rms, PitchClass: integer): boolean;
var
  Window: array[0..4095] of SmallInt;
  Sample: SmallInt;
  Energy: Int64;
  Gate: LongInt;
  Decision: TPreparedPitch;
begin
  Result := false;
  Rms := 0;
  PitchClass := -1;
  if RemoteBridgeIPC.CanRecoverPitch(PlayerIndex, ExpectedOwner, true) then
  begin
    Result := RemoteBridgeIPC.RecentPitch(PlayerIndex, ExpectedOwner, Decision, CenterHostUs + 42667);
    if Result then
    begin
      Rms := Decision.Rms;
      if Rms >= 96 then PitchClass := Decision.ChoirTone;
    end;
    Exit;
  end;
  if (ExpectedOwner = '') or (RemoteInputProcessor.AssignedPlayerId(PlayerIndex) <> ExpectedOwner) or
     not PhoneAudio.ReadCaptureWindow(PlayerIndex,
       CenterHostUs + Round(Length(Window) * 500000.0 / PhonePcmSampleRate),
       @Window[0], Length(Window), Gate, ExpectedOwner) then Exit;
  Energy := 0;
  for Sample in Window do Energy := Energy + Int64(Sample) * Sample;
  Rms := Round(Sqrt(Energy / Length(Window)));
  // The browser gate is useful for ordinary singing controls, but only the
  // host's sample assessment is used for choir bonuses.
  if Rms >= 96 then
  begin
    AnalyzeSamples(Window, Length(Window), PhonePcmSampleRate, 1, PhoneGateAbove);
    if ToneValid then PitchClass := Tone;
  end;
  Result := true;
end;

procedure TCaptureBuffer.SubmitPhonePcm(Samples: pointer; Count: integer; Gates: PByte; const Owner: UTF8String);
begin
  if (Count < 0) or (Count > 9600) or ((Count > 0) and (Samples = nil)) then Exit;
  if (fAudioFormat = nil) or (fAudioFormat.SampleRate <> 48000) or
    (fAudioFormat.Format <> asfS16) then
  begin
    StopCapture;
    FreeAndNil(fAudioFormat);
    fAudioFormat := TAudioFormatInfo.Create(1, 48000, asfS16);
    Clear;
  end;
  // Browser input already has its own gain controls. Do not inherit the global
  // physical-microphone boost, which can severely clip phone PCM.
  // No voice passthrough: avoid playing a delayed phone mic through speakers.
  FreeAndNil(fVoiceStream);
  if Count > 0 then ProcessNewBuffer(PByteArray(Samples), Count * SizeOf(smallint), false, false, 0, Gates, Owner);
end;

function TCaptureBuffer.ArrayIndexOfMinimum(const AValues: array of real): Integer;
var
  LValIdx: Integer;
  LMinIdx: Integer = 0;
begin
  if Length(AValues) = 0 then Exit(-1);

  for LValIdx := 1 to High(AValues) do
    if AValues[LValIdx] <= AValues[LMinIdx] then
      LMinIdx := LValIdx;

  Result := LMinIdx;
end;

procedure TCaptureBuffer.UpdateToneCandidatesSimple(const Correlation: TCorrelationArray);
const
  WeightEpsilon = 1.0e-9;
var
  Weights: array[0..NumHalftones-1] of double;
  idx: integer;
  candidateIdx: integer;
  bestIdx: integer;
  totalWeight: double;
begin
  fToneCandidateCount := 0;
  FillChar(fToneCandidates, SizeOf(fToneCandidates), 0);

  for idx := 0 to NumHalftones-1 do
  begin
    if Correlation[idx] > 0 then
      Weights[idx] := 1.0 / (Correlation[idx] + WeightEpsilon)
    else if Correlation[idx] < 0 then
      Weights[idx] := 1.0 / (Abs(Correlation[idx]) + WeightEpsilon)
    else
      Weights[idx] := 0;
  end;

  for candidateIdx := 0 to MaxToneCandidates-1 do
  begin
    bestIdx := -1;
    for idx := 0 to NumHalftones-1 do
    begin
      if Weights[idx] <= 0 then
        Continue;
      if (bestIdx = -1) or (Weights[idx] > Weights[bestIdx]) then
        bestIdx := idx;
    end;
    if bestIdx < 0 then
      Break;

    fToneCandidates[fToneCandidateCount].ToneAbs := bestIdx;
    fToneCandidates[fToneCandidateCount].Frequency := Frequencies[bestIdx];
    fToneCandidates[fToneCandidateCount].Correlation := Correlation[bestIdx];
    fToneCandidates[fToneCandidateCount].Confidence := Weights[bestIdx];
    Weights[bestIdx] := -1;
    Inc(fToneCandidateCount);
  end;

  if (fToneCandidateCount = 0) and (ToneAbs >= 0) then
  begin
    fToneCandidates[0].ToneAbs := ToneAbs;
    fToneCandidates[0].Frequency := Frequencies[ToneAbs];
    fToneCandidates[0].Correlation := 0;
    fToneCandidates[0].Confidence := 1;
    fToneCandidateCount := 1;
  end;

  totalWeight := 0;
  for idx := 0 to fToneCandidateCount-1 do
    totalWeight := totalWeight + fToneCandidates[idx].Confidence;
  if (totalWeight > 0) and (fToneCandidateCount > 0) then
    for idx := 0 to fToneCandidateCount-1 do
      fToneCandidates[idx].Confidence := fToneCandidates[idx].Confidence / totalWeight;
end;

procedure TCaptureBuffer.SetFrequenciesAndDelays(SampleRate: double);
var
  ToneIndex:   integer;
begin
  for ToneIndex := 0 to NumHalftones-1 do
  begin
    // Freq(ToneIndex) = 440 Hz * 2^((ToneIndex-33)/12) --> Freq(ToneIndex=0) = 65.4064 Hz = C2
    Frequencies[ToneIndex] := BaseToneFreq * Power(2, (ToneIndex-33)/12);
    FractionalDelays[ToneIndex] := SampleRate / Frequencies[ToneIndex];
    Delays[ToneIndex] := Round(FractionalDelays[ToneIndex]);
  end;
end;

// Several cycles can fit a lower note better than one slightly detuned
// cycle fits its nearest semitone. Verify a shorter period in the central
// half, away from adjacent notes and the circular seam.
function TCaptureBuffer.ResolveRepeatedPeriod(const Samples: array of smallint; Count, Best: integer): integer;
const
  // Round(12 * Log2(N)) for the four-octave detector range.
  Semitones: array[2..16] of integer = (12,19,24,28,31,34,36,38,40,42,43,44,46,47,48);
var
  I, N, D, First, Last: integer;
  Lag, Fraction, Error, Budget, Mean: double;
begin
  Result := Best;
  if (Best < 0) or (Best + 12 >= NumHalftones) then Exit;
  First := Length(Samples) - Count + Count div 4;
  Last := High(Samples) - Count div 4;
  Mean := 0;
  for I := First to Last do Mean := Mean + Samples[I];
  Mean := Mean / (Last - First + 1);
  Budget := 0;
  for I := First to Last do Budget := Budget + Abs(Samples[I] - Mean);
  if Budget = 0 then Exit;
  Budget := Budget * 0.01;
  for N := High(Semitones) downto Low(Semitones) do
  begin
    if Best + Semitones[N] >= NumHalftones then Continue;
    Lag := FractionalDelays[Best] / N;
    // Short local windows must still contain two cycles for comparison.
    if Lag > Count / 4 then Continue;
    D := Trunc(Lag);
    Fraction := Lag - D;
    Error := 0;
    for I := First to Last - D - 1 do
    begin
      Error := Error + Abs((1 - Fraction) * Samples[I + D] +
        Fraction * Samples[I + D + 1] - Samples[I]);
      if Error > Budget then Break;
    end;
    if Error <= Budget then Exit(Best + Semitones[N]);
  end;
end;

function TCaptureBuffer.AnalyzePitch(PDA: TPDAType; const Samples: array of smallint; Count: integer; SampleRate: double): boolean;
var
  Correlation: TCorrelationArray;
begin
  // prepare to analyze
  SetFrequenciesAndDelays(SampleRate);

  // analyze halftones
  // Note: at the lowest tone (~65 Hz) and a buffer-size of 4096
  // at 44.1 (or 48 kHz) only 6 (or 5) samples are compared, this might be
  // too few samples -> use a bigger buffer-size
  case PDA of
    PDA_AMDF:
      begin
        Correlation := AverageMagnitudeDifference(Samples, Count);
        ToneAbs := ArrayIndexOfMinimum(Correlation);
      end;
    PDA_CAMDF:
      begin
        Correlation := CircularAverageMagnitudeDifference(Samples, Count);
        ToneAbs := ArrayIndexOfMinimum(Correlation);
        ToneAbs := ResolveRepeatedPeriod(Samples, Count, ToneAbs);
      end;
  end;

  if ToneAbs < 0 then
  begin
    RawToneValid := false;
    RawTone := -1;
    RawToneAbs := -1;
    UpdateToneCandidatesSimple(Correlation);
    Result := false;
    Exit;
  end;

  Tone := ToneAbs mod 12;
  RawToneValid := true;
  RawTone := Tone;
  RawToneAbs := ToneAbs;
  UpdateToneCandidatesSimple(Correlation);
  Result := true;
end;

// Average Magnitude Difference Function (AMDF) is defined as
//   D(\tau)=\frac{1}{N-\tau-1}\sum_{n=0}^{N-\tau-1}|x(n) - x(n+\tau)|
// where \tau = Delay, n = SampleIndex, N = AnalysisBufferSize, x = AnalysisBuffer
// See: Equation (1) in http://www.utdallas.edu/~hxb076000/citing_papers/Muhammad%20Extended%20Average%20Magnitude%20Difference.pdf
function TCaptureBuffer.AverageMagnitudeDifference(const Samples: array of smallint; Count: integer): TCorrelationArray;
var
  ToneIndex:   integer;
  Correlation: TCorrelationArray;
  SampleIndex: integer; // index of sample to analyze
begin
  // accumulate the magnitude differences for samples in Samples
  for ToneIndex := 0 to NumHalftones-1 do
    begin
      Correlation[ToneIndex] := 0;
      for SampleIndex := 0 to (Count-Delays[ToneIndex]-1) do
      begin
        Correlation[ToneIndex] := Correlation[ToneIndex] + Abs(
          Samples[Length(Samples)-Count+SampleIndex] -
          Samples[Length(Samples)-Count+SampleIndex+Delays[ToneIndex]]);
      end;
      if Count > Delays[ToneIndex] then
        Correlation[ToneIndex] := Correlation[ToneIndex] / (Count-Delays[ToneIndex])
      else
        Correlation[ToneIndex] := MaxDouble;
    end;

  // return average magnitude difference
  Result := Correlation;
end;


// Circular Average Magnitude Difference Function (CAMDF) is defined as
//   D_C(\tau)=\sum_{n=0}^{N-1}|x(mod(n+\tau, N)) - x(n)|
// where \tau = Delay, n = SampleIndex, N = Count, x = Samples
// See: Equation (4) in http://www.utdallas.edu/~hxb076000/citing_papers/Muhammad%20Extended%20Average%20Magnitude%20Difference.pdf
function TCaptureBuffer.CircularAverageMagnitudeDifference(const Samples: array of smallint; Count: integer): TCorrelationArray;
var
  ToneIndex:   integer;
  Correlation: TCorrelationArray;
  SampleIndex: integer; // index of sample to analyze
  Delay, Offset, Mask: integer;
  Fraction, Delayed: double;
begin
  Mask := Count - 1;
  Offset := Length(Samples) - Count;
  // accumulate the magnitude differences for samples in Samples
  for ToneIndex := 0 to NumHalftones-1 do
  begin
    Correlation[ToneIndex] := 0;
    Delay := Trunc(FractionalDelays[ToneIndex]);
    Fraction := FractionalDelays[ToneIndex] - Delay;
    for SampleIndex := 0 to Count - 1 do
    begin
      Delayed := (1 - Fraction) * Samples[Offset + ((SampleIndex + Delay) and Mask)] +
        Fraction * Samples[Offset + ((SampleIndex + Delay + 1) and Mask)];
      Correlation[ToneIndex] := Correlation[ToneIndex] +
        Abs(Delayed - Samples[Offset + SampleIndex]);
    end;
    Correlation[ToneIndex] := Correlation[ToneIndex] / Count;
  end;

  // return circular average magnitude difference
  Result := Correlation;
end;

function TCaptureBuffer.MaxSampleVolume: single;
var Clipped: boolean;
begin
  Result := MaxSampleVolume(Clipped);
end;

function TCaptureBuffer.MaxSampleVolume(out Clipped: boolean): single;
var
  lSampleIndex: integer;
  Sample, MaxVolume: integer;
begin
  Clipped := false;
  if FPhonePeak > 0 then
  begin
    Clipped := FPhonePeak >= High(SmallInt);
    Exit(FPhonePeak / 32768.0);
  end;
  MaxVolume := 0;
  LockAnalysisBuffer();
  try
    for lSampleIndex := Length(AnalysisBuffer) - CaptureWindowSamples to High(AnalysisBuffer) do
    begin
      Sample := AnalysisBuffer[lSampleIndex];
      if (Sample = Low(SmallInt)) or (Sample = High(SmallInt)) then
        Clipped := true;
      if Abs(Sample) > MaxVolume then
        MaxVolume := Abs(Sample);
    end;
    MaxVolume := MaxVolume * AnalysisGain;
  finally
    UnlockAnalysisBuffer();
  end;

  Clipped := Clipped or (MaxVolume > High(SmallInt));
  Result := Min(1.0, MaxVolume / -Low(SmallInt));
end;

const
  ToneStrings: array[0..11] of string = (
    'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'
  );

function ToneAbsToString(const ToneAbs: integer): string;
begin
  if ToneAbs < 0 then
    Exit('-');
  Result := ToneStrings[ToneAbs mod 12] + IntToStr(ToneAbs div 12 + ToneStringOctaveOffset);
end;

function TCaptureBuffer.GetToneString: string;
begin
  if (ToneValid) then
    Result := ToneAbsToString(ToneAbs)
  else
    Result := '-';
end;

procedure TCaptureBuffer.BoostBuffer(Buffer: PByteArray; Size: integer);
var
  i:            integer;
  Value:        longint;
  SampleCount:  integer;
  SampleBuffer: PSmallIntArray; // buffer handled as array of samples
  Boost:        byte;
begin
  // TODO: set boost per device
  case Ini.MicBoost of
    0:   Boost := 1;
    1:   Boost := 2;
    2:   Boost := 4;
    3:   Boost := 8;
    else Boost := 1;
  end;

  // at the moment we will boost SInt16 data only
  if (AudioFormat.Format = asfS16) then
  begin
    // interpret buffer as buffer of bytes
    SampleBuffer := PSmallIntArray(Buffer);
    SampleCount := Size div AudioFormat.FrameSize;

    // boost buffer
    for i := 0 to SampleCount-1 do
    begin
      Value := SampleBuffer^[i] * Boost;

      if Value > High(Smallint) then
        Value := High(Smallint);

      if Value < Low(Smallint) then
        Value := Low(Smallint);

      SampleBuffer^[i] := Value;
    end;
  end;
end;

procedure TCaptureBuffer.StartCapture(Format: TAudioFormatInfo);
begin
  // free old audio-format info
  FreeAndNil(fAudioFormat);
  // copy the new input-device audio-format ...
  fAudioFormat := Format.Copy;
  // and adjust it because capture buffers are always mono
  fAudioFormat.Channels := 1;

  if (Ini.VoicePassthrough = 1) and not MonitorOnly then
  begin
    // TODO: map odd players to the left and even players to the right speaker
    fVoiceStream := AudioPlayback.CreateVoiceStream(fAudioFormat);
  end;
end;

procedure TCaptureBuffer.StopCapture();
begin
  FreeAndNil(fVoiceStream);
end;

{ TAudioInputProcessor }

constructor TAudioInputProcessor.Create;
var
  i: integer;
begin
  inherited;
  WarnedDevices := TStringList.Create;
  SetLength(Sound, UIni.IMaxPlayerCount);
  for i := 0 to High(Sound) do
    Sound[i] := TCaptureBuffer.Create;
end;

destructor TAudioInputProcessor.Destroy;
var
  i: integer;
begin
  WarnedDevices.Free;
  for i := 0 to High(Sound) do
  begin
    Sound[i].Free;
    FreeAndNil(PhoneCalibrationBuffers[i]);
  end;
  SetLength(Sound, 0);
  inherited;
end;

// updates InputDeviceConfig with current input-device information
// See: TIni.LoadInputDeviceCfg()
procedure TAudioInputProcessor.UpdateInputDeviceConfig;
var
  deviceIndex:    integer;
  newDevice:      boolean;
  deviceIniIndex: integer;
  deviceCfg:      PInputDeviceConfig;
  device:         TAudioInputDevice;
  channelCount:   integer;
  channelIndex:   integer;
  i:              integer;
  seedCfg:        TInputDeviceConfig;
  newDevices:     array of integer; // DeviceList indices not in the config yet
  usedPlayers:    array of integer;

  function PlayerUsed(Player: integer): boolean;
  var
    j: integer;
  begin
    Result := false;
    for j := 0 to High(usedPlayers) do
      if (usedPlayers[j] = Player) then
        Exit(true);
  end;

begin
  newDevices := nil;
  usedPlayers := nil;

  // Input devices - append detected soundcards
  for deviceIndex := 0 to High(DeviceList) do
  begin
    newDevice := true;
    //Search for Card in List
    for deviceIniIndex := 0 to High(Ini.InputDeviceConfig) do
    begin
      deviceCfg := @Ini.InputDeviceConfig[deviceIniIndex];
      device := DeviceList[deviceIndex];

      if (deviceCfg.Name = Trim(device.Name)) then
      begin
        newDevice := false;

        // store highest channel index as an offset for the new channels
        channelIndex := High(deviceCfg.ChannelToPlayerMap);
        // add missing channels or remove non-existing ones
        SetLength(deviceCfg.ChannelToPlayerMap, device.AudioFormat.Channels);
        // assign added channels to no player
        for i := channelIndex+1 to High(deviceCfg.ChannelToPlayerMap) do
        begin
          deviceCfg.ChannelToPlayerMap[i] := CHANNEL_OFF;
        end;

        // associate ini-index with device
        device.CfgIndex := deviceIniIndex;
        break;
      end;
    end;

    //If not in List -> Add
    if newDevice then
    begin
      // resize list
      SetLength(Ini.InputDeviceConfig, Length(Ini.InputDeviceConfig)+1);
      deviceCfg := @Ini.InputDeviceConfig[High(Ini.InputDeviceConfig)];
      device := DeviceList[deviceIndex];

      // associate ini-index with device
      device.CfgIndex := High(Ini.InputDeviceConfig);

      deviceCfg.Name := Trim(device.Name);
      deviceCfg.Latency := LATENCY_AUTODETECT;

      channelCount := device.AudioFormat.Channels;
      SetLength(deviceCfg.ChannelToPlayerMap, channelCount);

      for channelIndex := 0 to channelCount-1 do
      begin
        // Do not set any default on first start of USDX.
        // Otherwise most probably the wrong device (internal sound card)
        // will be selected.
        // It is better to force the user to configure the mics himself.
        deviceCfg.ChannelToPlayerMap[channelIndex] := CHANNEL_OFF;
      end;

      SetLength(newDevices, Length(newDevices)+1);
      newDevices[High(newDevices)] := deviceIndex;
    end;
  end;

  if (Length(newDevices) = 0) then
    Exit;

  // Offline devices still own their saved slots when they reconnect.
  for deviceIniIndex := 0 to High(Ini.InputDeviceConfig) do
  begin
    deviceCfg := @Ini.InputDeviceConfig[deviceIniIndex];
    for channelIndex := 0 to High(deviceCfg.ChannelToPlayerMap) do
    begin
      if (deviceCfg.ChannelToPlayerMap[channelIndex] <> CHANNEL_OFF) then
      begin
        SetLength(usedPlayers, Length(usedPlayers)+1);
        usedPlayers[High(usedPlayers)] := deviceCfg.ChannelToPlayerMap[channelIndex];
      end;
    end;
  end;

  // A new device known under another audio input backend (e.g. after
  // switching from PortAudio to SDL) takes over its player assignment,
  // except for players that already have a microphone here.
  for i := 0 to High(newDevices) do
  begin
    deviceCfg := @Ini.InputDeviceConfig[DeviceList[newDevices[i]].CfgIndex];
    if not Ini.FindInputDeviceConfigInOtherBackends(deviceCfg.Name, seedCfg) then
      continue;
    for channelIndex := 0 to Min(Length(deviceCfg.ChannelToPlayerMap), Length(seedCfg.ChannelToPlayerMap))-1 do
    begin
      if (seedCfg.ChannelToPlayerMap[channelIndex] = CHANNEL_OFF) or
         PlayerUsed(seedCfg.ChannelToPlayerMap[channelIndex]) then
        continue;
      deviceCfg.ChannelToPlayerMap[channelIndex] := seedCfg.ChannelToPlayerMap[channelIndex];
      SetLength(usedPlayers, Length(usedPlayers)+1);
      usedPlayers[High(usedPlayers)] := seedCfg.ChannelToPlayerMap[channelIndex];
    end;
    deviceCfg.Latency := seedCfg.Latency;
    Log.LogStatus('Took over the player assignment of "' + deviceCfg.Name +
        '" from another audio input backend', 'UpdateInputDeviceConfig');
  end;
end;

function TAudioInputProcessor.ValidateSettings: integer;
var
  I, J: integer;
  PlayerID: integer;
  MaxPlayerID: integer;
  PlayerMap: array [0 .. UIni.IMaxPlayerCount - 1] of boolean;
  InputDevice: TAudioInputDevice;
  InputDeviceCfg: PInputDeviceConfig;
begin
  MaxPlayerID := Length(PlayerMap);

  // mark all players as unassigned
  for I := 0 to High(PlayerMap) do
    PlayerMap[I] := false;

  // iterate over all active devices
  for I := 0 to High(DeviceList) do
  begin
    InputDevice := DeviceList[I];
    InputDeviceCfg := @Ini.InputDeviceConfig[InputDevice.CfgIndex];
    // iterate over all channels of the current devices
    for J := 0 to High(InputDeviceCfg.ChannelToPlayerMap) do
    begin
      // get player that was mapped to the current device channel
      PlayerID := InputDeviceCfg.ChannelToPlayerMap[J];
      if (PlayerID <> CHANNEL_OFF) then
      begin
        // avoid out-of-bounds access when switching between game versions with different max player counts
        if (PlayerID < 1) or (PlayerID > MaxPlayerID) then
          continue;

        // check if player is already assigned to another device/channel
        if (PlayerMap[PlayerID - 1]) then
        begin
          Result := PlayerID;
          Exit;
        end;

        // mark player as assigned to a device
        PlayerMap[PlayerID - 1] := true;
      end;
    end;
  end;
  Result := 0;
end;

var
  CalibrationOutput: UTF8String;
  OutputGeneration: QWord;

procedure SetCalibrationOutput(const Endpoint: UTF8String);
var Capture: TCaptureBuffer;
begin
  CalibrationOutput := Endpoint;
  Inc(OutputGeneration);
  if singleton_AudioInputProcessor = nil then Exit;
  for Capture in singleton_AudioInputProcessor.Sound do
    if Assigned(Capture) then
    begin
      Capture.PhysicalDelayMs := -1;
      Capture.PhonePriorKey := '';
      Capture.PhonePriorMs := -1;
      Capture.PhoneTiming := Default(TPhoneTiming);
    end;
end;

function OutputRoute: UTF8String;
begin
  Result := CalibrationOutput;
  if Result = '' then Result := 'session-' + IntToStr(OutputGeneration);
  Result := Result + ':' + IntToStr(Ini.AudioOutputBufferSizeIndex);
  if Assigned(AudioPlayback) then Result := AudioPlayback.GetName + ':' + Result;
end;

function TAudioInputProcessor.PhysicalMicKey(Slot: integer): string;
var Device: TAudioInputDevice;
    Channel: integer;
    Id: UTF8String;
    Kind: char;
begin
  Result := '';
  if (Slot < 0) or (Slot > High(Sound)) or not Assigned(Sound[Slot]) or
     RemoteSingerAssigned(Slot) then Exit;
  for Device in DeviceList do
    if Assigned(Device) then
      for Channel := 0 to High(Device.CaptureChannel) do
        if Device.CaptureChannel[Channel] = Sound[Slot] then
        begin
          Id := Device.CaptureEndpoint;
          Kind := 'M';
          if Id = '' then
          begin
            Kind := 'S';
            Id := Device.Name + ':' + Device.CaptureAttachment;
          end;
          Id := ActiveAudioInputBackend + ':' + OutputRoute + ':' + Id + ':' + IntToStr(Channel);
          if Assigned(Device.AudioFormat) then Id := Id + ':' + IntToStr(Round(Device.AudioFormat.SampleRate));
          if (Device.CfgIndex >= 0) and (Device.CfgIndex <= High(Ini.InputDeviceConfig)) then
            Id := Id + ':' + IntToStr(Ini.InputDeviceConfig[Device.CfgIndex].Latency);
          if CalibrationOutput = '' then Kind := 'S';
          Exit(Kind + MD5Print(MD5String(Id)));
        end;
end;

function TAudioInputProcessor.MissingMicDelays(Count: integer): cardinal;
var Slot: integer;
    Key: string;
begin
  Result := 0;
  for Slot := 0 to Min(Count, Length(Sound))-1 do
  begin
    Key := PhysicalMicKey(Slot);
    if Key = '' then Continue;
    Sound[Slot].PhysicalDelayMs := Ini.KnownMicDelay(Key);
    if (Sound[Slot].PhysicalDelayMs < 0) and (SkippedMicKeys[Slot] <> Key) then
      Result := Result or (cardinal(1) shl Slot);
  end;
end;

procedure TAudioInputProcessor.SkipMicDelays(Count: integer);
var Slot: integer;
    Missing: cardinal;
begin
  // Only for this launch and route. Leave configured/manual values intact.
  Missing := MissingMicDelays(Count);
  for Slot := 0 to High(SkippedMicKeys) do
    if (Missing and (cardinal(1) shl Slot)) <> 0 then
      SkippedMicKeys[Slot] := PhysicalMicKey(Slot);
end;

// Scope the hint to the browser's persistent calibration ID and this host.
// A singer moving to another computer should not carry its speaker delay.
function PhoneDelayKey(Slot: integer; const Owner: UTF8String): string;
var Current, Id: UTF8String;
begin
  Result := '';
  RemoteInputProcessor.GetAssignedPlayerIds(Slot, Current, Id);
  if (Owner = Current) and (Id <> Current) and (Length(Id) = 32) then
  begin
    Result := 'P' + MD5Print(MD5String(OutputRoute + ':' + Id));
    if CalibrationOutput = '' then Result[1] := 'S';
  end;
end;

procedure TAudioInputProcessor.RememberPhoneDelays;
var Slot, Estimate: integer;
begin
  for Slot := 0 to High(Sound) do
    if Assigned(Sound[Slot]) then
      with Sound[Slot] do
        if (PhonePriorKey <> '') and PhoneTiming.StableEstimate(Estimate) and
           (PhonePriorKey = PhoneDelayKey(Slot, PhoneTiming.Owner)) then
        begin
          Dec(Estimate, PhonePriorTrimMs);
          if (Estimate >= 0) and ((PhonePriorMs < 0) or (Abs(Estimate - PhonePriorMs) >= 20)) then
            Ini.RememberMicDelay(PhonePriorKey, Estimate);
        end;
end;

procedure TAudioInputProcessor.CountPhysicalChannels(var Counts: array of integer);
var
  Slot, Channel: integer;
  Device: TAudioInputDevice;
begin
  for Slot := 0 to High(Counts) do Counts[Slot] := 0;
  for Device in DeviceList do
    if Assigned(Device) and (Device.CfgIndex >= 0) and
       (Device.CfgIndex < Length(Ini.InputDeviceConfig)) then
      with Ini.InputDeviceConfig[Device.CfgIndex] do
        for Channel := 0 to High(ChannelToPlayerMap) do
        begin
          Slot := ChannelToPlayerMap[Channel] - 1;
          if (Channel < Length(Device.CaptureChannel)) and (Slot >= 0) and (Slot < Length(Counts)) then
            Inc(Counts[Slot]);
        end;
end;

function TAudioInputProcessor.CheckPlayersConfig(PlayerCount: cardinal;
  var PlayerState: TBooleanDynArray): integer;
var
  Counts: array[0..UIni.IMaxPlayerCount-1] of integer;
  I: integer;
begin
  CountPhysicalChannels(Counts);
  SetLength(PlayerState, PlayerCount);
  Result := 0;
  for I := 0 to High(PlayerState) do
  begin
    PlayerState[I] := (I < Length(Counts)) and (Counts[I] > 0);
    if not PlayerState[I] and (Result = 0) then Result := I + 1;
  end;
end;

function TAudioInputProcessor.CheckPlayersConfig(PlayerCount: cardinal): integer;
var
  PlayerState: TBooleanDynArray;
begin
  Result := CheckPlayersConfig(PlayerCount, PlayerState);
end;

function TAudioInputProcessor.ConfiguredPlayerCount(LocalCount: integer; out Slots: cardinal): integer;
var Local: TBooleanDynArray; I: integer;
begin
  CheckPlayersConfig(UIni.IMaxPlayerCount, Local);
  Slots := 0;
  Result := 0;
  for I := 0 to High(Local) do
    if ((I < LocalCount) and Local[I]) or RemoteInputProcessor.HasAssignedPlayer(I) then
    begin
      Slots := Slots or (cardinal(1) shl I);
      Result := I + 1;
    end;
end;

{*
 * Handles captured microphone input data.
 * Params:
 *   Buffer - buffer of signed 16bit interleaved stereo PCM-samples.
 *     Interleaved means that a right-channel sample follows a left-
 *     channel sample and vice versa (0:left[0],1:right[0],2:left[1],...).
 *   Length - number of bytes in Buffer
 *   InputDevice - device the data was captured from
 *}
procedure TAudioInputProcessor.HandleMicrophoneData(Buffer: PByteArray; Size: integer; InputDevice: TAudioInputDevice);
var
  MultiChannelBuffer:      PByteArray;  // buffer handled as array of bytes (offset relative to channel)
  SingleChannelBuffer:     PByteArray;  // temporary buffer for new samples per channel
  SingleChannelBufferSize: integer;
  ChannelIndex:            integer;
  CaptureChannel:          TCaptureBuffer;
  AudioFormat:             TAudioFormatInfo;
  SampleSize:              integer;
  SamplesPerChannel:       integer;
  i:                       integer;
  SourcePtr:               PByte;
  DestPtr:                 PByte;
  CaptureEndUs:            int64;
begin
  CaptureEndUs := MonotonicMicroseconds;
  AudioFormat := InputDevice.AudioFormat;
  if (AudioFormat = nil) then
    Exit;

  SampleSize := AudioSampleSize[AudioFormat.Format];
  if (SampleSize <= 0) or (AudioFormat.FrameSize <= 0) then
    Exit;

  SamplesPerChannel := Size div AudioFormat.FrameSize;
  if (SamplesPerChannel <= 0) then
    Exit;

  SingleChannelBufferSize := SamplesPerChannel * SampleSize;
  if (SingleChannelBufferSize <= 0) then
    Exit;

  GetMem(SingleChannelBuffer, SingleChannelBufferSize);
  try
    // process channels
    for ChannelIndex := 0 to High(InputDevice.CaptureChannel) do
    begin
      CaptureChannel := InputDevice.CaptureChannel[ChannelIndex];
      // check if a capture buffer was assigned, otherwise there is nothing to do
      if CaptureChannel <> nil then
      begin
        // Use pointer arithmetic instead of open-array indexing to avoid range
        // checks on bogus channel layouts reported by some devices.
        MultiChannelBuffer := Buffer;
        SourcePtr := PByte(MultiChannelBuffer);
        Inc(SourcePtr, ChannelIndex * SampleSize);

        DestPtr := PByte(SingleChannelBuffer);

        // separate channel-data from interleaved multi-channel (e.g. stereo) data
        for i := 0 to SamplesPerChannel-1 do
        begin
          Move(SourcePtr^, DestPtr^, SampleSize);
          Inc(SourcePtr, AudioFormat.FrameSize);
          Inc(DestPtr, SampleSize);
        end;
        CaptureChannel.ProcessNewBuffer(SingleChannelBuffer, SingleChannelBufferSize, true, true, CaptureEndUs);
      end;
    end;
  finally
    FreeMem(SingleChannelBuffer);
  end;
end;

{ TAudioInputBase }

function TAudioInputBase.FinalizeRecord: boolean;
var
  i: integer;
begin
  for i := 0 to High(AudioInputProcessor.DeviceList) do
    AudioInputProcessor.DeviceList[i].Free();
  AudioInputProcessor.DeviceList := nil;
  SeenDeviceNames := nil;
  Result := true;
end;

procedure TAudioInputBase.PrepareDeviceScan(AScanMode: TAudioInputScanMode);
begin
  ScanMode := AScanMode;
  SeenDeviceNames := nil;
  LastError := '';
end;

function TAudioInputBase.GetLastError(): UTF8String;
begin
  Result := LastError;
end;

function TAudioInputBase.GetFoundDeviceCount(): integer;
begin
  // every enumerated input device passes UnifyDeviceName() before probing
  Result := Length(SeenDeviceNames);
end;

function TAudioInputBase.BackendKnownUnavailable(const Id: UTF8String; out Reason: UTF8String): boolean;
begin
  // unknown until the backend is started
  Reason := '';
  Result := false;
end;

function TAudioInputBase.IsDeviceAssigned(const name: UTF8String): boolean;
var
  DeviceIniIndex: integer;
  ChannelIndex: integer;
  DeviceCfg: PInputDeviceConfig;
begin
  Result := false;

  for DeviceIniIndex := 0 to High(Ini.InputDeviceConfig) do
  begin
    DeviceCfg := @Ini.InputDeviceConfig[DeviceIniIndex];
    if (DeviceCfg.Name <> Trim(name)) then
      continue;

    for ChannelIndex := 0 to High(DeviceCfg.ChannelToPlayerMap) do
    begin
      if (DeviceCfg.ChannelToPlayerMap[ChannelIndex] <> CHANNEL_OFF) then
      begin
        Result := true;
        Exit;
      end;
    end;

    Exit;
  end;
end;

function TAudioInputBase.IsDeviceKnown(const name: UTF8String): boolean;
var
  DeviceIniIndex: integer;
begin
  Result := false;
  for DeviceIniIndex := 0 to High(Ini.InputDeviceConfig) do
  begin
    if (Ini.InputDeviceConfig[DeviceIniIndex].Name = Trim(name)) then
    begin
      Result := true;
      Exit;
    end;
  end;
end;

function TAudioInputBase.ShouldProbeDevice(const name: UTF8String): boolean;
var
  OtherCfg: TInputDeviceConfig;
begin
  // A device this backend has not seen yet is also opened if it has players
  // under another backend: UpdateInputDeviceConfig takes them over (e.g. after
  // a fallback at start to a backend that was never set up).
  Result := (ScanMode = aimFull) or IsDeviceAssigned(name) or
      (not IsDeviceKnown(name) and Ini.FindInputDeviceConfigInOtherBackends(Trim(name), OtherCfg));
end;

{*
 * Start capturing on all used input-device.
 *}
function TAudioInputBase.IsCapturing: boolean;
begin
  Result := Started;
end;

procedure TAudioInputBase.CaptureStart(PlayerCount: integer; MonitorOnly: boolean; LocalLimit: integer);
var
  S:            integer;
  DeviceIndex:  integer;
  ChannelIndex: integer;
  Device:       TAudioInputDevice;
  DeviceCfg:    PInputDeviceConfig;
  DeviceUsed:   boolean;
  Player:       integer;
  FailedDevices: UTF8String;
  DeviceKey: UTF8String;
begin
  if (Started) then
    CaptureStop();

  if PlayerCount < 0 then PlayerCount := PlayersPlay;
  PlayerCount := EnsureRange(PlayerCount, 0, Length(AudioInputProcessor.Sound));
  FailedDevices := '';

  // reset buffers
  for S := 0 to High(AudioInputProcessor.Sound) do
  begin
    AudioInputProcessor.Sound[S].Clear;
    AudioInputProcessor.Sound[S].MonitorOnly := MonitorOnly;
  end;

  // start capturing on each used device
  for DeviceIndex := 0 to High(AudioInputProcessor.DeviceList) do
  begin
    Device := AudioInputProcessor.DeviceList[DeviceIndex];
    if not assigned(Device) then
      continue;
    DeviceCfg := @Ini.InputDeviceConfig[Device.CfgIndex];

    DeviceUsed := false;

    // check if device is used
    for ChannelIndex := 0 to High(DeviceCfg.ChannelToPlayerMap) do
    begin
      Player := DeviceCfg.ChannelToPlayerMap[ChannelIndex] - 1;
      if (Player < 0) or (Player >= PlayerCount) or ((LocalLimit >= 0) and (Player >= LocalLimit)) or
         (not MonitorOnly and Assigned(Party) and (Party.TeamSingerPhoneId(Player) <> '')) then
      begin
        Device.LinkCaptureBuffer(ChannelIndex, nil);
      end
      else
      begin
        Device.LinkCaptureBuffer(ChannelIndex, AudioInputProcessor.Sound[Player]);
        DeviceUsed := true;
      end;
    end;

    // start device if used
    if (DeviceUsed) then
    begin
      Device.LastError := '';
      if not Device.Start() then
      begin
        Log.LogError('Could not start "' + Device.Name + '": ' + Device.LastError, 'TAudioInputBase.CaptureStart');
        // Failed inputs cannot supply a calibration sample. Relink on the next start.
        for ChannelIndex := 0 to High(Device.CaptureChannel) do
          Device.LinkCaptureBuffer(ChannelIndex, nil);
        // A persistent failure should not interrupt every song in a medley.
        DeviceKey := ActiveAudioInputBackend() + ':' + Device.Name;
        if not Assigned(ScreenPopupError) or (AudioInputProcessor.WarnedDevices.IndexOf(DeviceKey) >= 0) then
          Continue;
        AudioInputProcessor.WarnedDevices.Add(DeviceKey);
        if (FailedDevices <> '') then
          FailedDevices := FailedDevices + ', ';
        FailedDevices := FailedDevices + '"' + Device.Name + '"';
        if (Device.LastError <> '') then
          FailedDevices := FailedDevices + ' (' + Device.LastError + ')';
      end;
    end;
  end;

  Monitoring := MonitorOnly;
  // The other players keep working; tell the user which mic is silent.
  if (FailedDevices <> '') and assigned(ScreenPopupError) then
    ScreenPopupError.ShowPopup(Format(Language.Translate('AUDIO_INPUT_ERROR_DEVICE_START'), [FailedDevices]));

  Started := true;
end;

{*
 * Stop input-capturing on all soundcards.
 *}
procedure TAudioInputBase.CaptureStop(MonitorOnly: boolean);
var
  DeviceIndex:  integer;
  ChannelIndex: integer;
  Device:       TAudioInputDevice;
  DeviceCfg:    PInputDeviceConfig;
begin
  // A screen finishing its fade must not stop the next screen's song capture.
  if MonitorOnly and not Monitoring then Exit;
  for DeviceIndex := 0 to High(AudioInputProcessor.DeviceList) do
  begin
    Device := AudioInputProcessor.DeviceList[DeviceIndex];
    if not assigned(Device) then
      continue;

    Device.Stop();

    // disconnect capture buffers
    DeviceCfg := @Ini.InputDeviceConfig[Device.CfgIndex];
    for ChannelIndex := 0 to High(DeviceCfg.ChannelToPlayerMap) do
      Device.LinkCaptureBuffer(ChannelIndex, nil);
  end;

  Started := false;
  Monitoring := false;
end;

function TAudioInputBase.UnifyDeviceName(const name: UTF8String; deviceIndex: integer): UTF8String;
var
  count: integer; // count of devices with this name

  function IsDuplicate(const name: UTF8String): boolean;
  var
    i: integer;
  begin
    Result := false;
    // search already seen devices with same description
    for i := 0 to High(SeenDeviceNames) do
    begin
      if (SeenDeviceNames[i] = name) then
      begin
        Result := true;
        Break;
      end;
    end;
  end;

begin
  count := 1;
  result := name;

  // if there is another device with the same ID, search for an available name
  while (IsDuplicate(result)) do
  begin
    Inc(count);
    // set description
    result := name + ' ('+IntToStr(count)+')';
  end;

  SetLength(SeenDeviceNames, Length(SeenDeviceNames) + 1);
  SeenDeviceNames[High(SeenDeviceNames)] := result;
end;

end.
