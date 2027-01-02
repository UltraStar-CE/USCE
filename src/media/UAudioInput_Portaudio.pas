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
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/media/UAudioInput_Portaudio.pas $
 * $Id: UAudioInput_Portaudio.pas 2665 2010-10-14 08:00:23Z k-m_schindler $
 *}

unit UAudioInput_Portaudio;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I ../switches.inc}

uses
  Classes,
  SysUtils,
  UMusic;

implementation

uses
  portaudio,
{$IFDEF LINUX}
  Dynlibs,
  UUSBCaptureIdentity,
{$ENDIF}
{$IFDEF DARWIN}
  MacOSAll,
{$ENDIF}
  ctypes,
{$IF Defined(MSWINDOWS)}
  Windows,
{$ELSEIF Defined(UNIX) and not Defined(DARWIN)}
  dl,
{$IFEND}
  UAudioCore_Portaudio,
  UUnicodeUtils,
  UTextEncoding,
  UIni,
  ULanguage,
  ULog,
  UMain,
  URecord;

type
  TAudioInput_Portaudio = class(TAudioInputBase)
    private
      AudioCore: TAudioCore_Portaudio;
      Initialized: boolean;
      HostApiType: TPaHostApiTypeId; // selected by SelectBackend()
      function EnumDevices(): boolean;
    public
      function GetName: string; override;
      function GetBackendIds(): TAudioInputBackendIds; override;
      function SelectBackend(const Id: UTF8String): boolean; override;
      function BackendKnownUnavailable(const Id: UTF8String; out Reason: UTF8String): boolean; override;
      function InitializeRecord(ScanMode: TAudioInputScanMode): boolean; override;
      function FinalizeRecord: boolean; override;
  end;

  TPortaudioInputDevice = class(TAudioInputDevice)
    private
      ListedOnly: boolean;
      RecordStream: PPaStream;
      PaDeviceIndex:  TPaDeviceIndex;
{$IFDEF MSWINDOWS}
      IsWasapi: boolean;
{$ENDIF}
      CaptureWanted: boolean;
      NextRetry: System.QWord;
{$IF Defined(LINUX) or Defined(DARWIN)}
      CaptureIdentity, CaptureModel: UTF8String;
      ActiveIdentity, ActiveAttachment: UTF8String;
      CapturePCM, ActivePCM: integer;
      ActiveIndex: TPaDeviceIndex;
      function CaptureAvailable(Index: TPaDeviceIndex; const Identity, Attachment: UTF8String;
        PCM: integer; Verified: boolean): boolean;
      function Reopen(): boolean;
{$ENDIF}
      function StartDevice(Index: TPaDeviceIndex; AllowTwin: boolean): boolean;
      function Open(Index: TPaDeviceIndex; AllowTwin: boolean): boolean;
    protected
      procedure CheckCapture(Now: System.QWord); override;
    public
      function Close(): boolean;
      function Start(): boolean; override;
      function Stop():  boolean; override;

      function DetermineInputLatency(Info: PPaDeviceInfo): TPaTime;
  end;

function MicrophoneCallback(input: pointer; output: pointer; frameCount: culong;
      timeInfo: PPaStreamCallbackTimeInfo; statusFlags: TPaStreamCallbackFlags;
      inputDevice: TAudioInputDevice): cint; cdecl; forward;

function MicrophoneTestCallback(input: pointer; output: pointer; frameCount: culong;
      timeInfo: PPaStreamCallbackTimeInfo; statusFlags: TPaStreamCallbackFlags;
      inputDevice: pointer): cint; cdecl; forward;

{**
 * Converts a string returned by Portaudio into UTF8.
 * If the string already is in UTF8 no conversion is performed, otherwise
 * the local encoding is used. 
 *}
function ConvertPaStringToUTF8(const Str: RawByteString): UTF8String;
begin
  if (IsUTF8String(Str)) then
    Result := Str
  else
    Result := DecodeStringUTF8(Str, encLocale);  
end;

{$IF Defined(MSWINDOWS)}
type
  TPaAsio_GetInputChannelName = function(device: TPaDeviceIndex; channelIndex: cint;
      channelName: PPAnsiChar): TPaError; cdecl;

// Fills Device.ChannelName with the names the ASIO driver gives its inputs.
// ASIO shows a whole driver as one device (ASIO4ALL even merges several
// sound cards), so the names are the only way to tell the channels apart.
// PortAudio reads them in Pa_Initialize, so this does not call the driver.
// Looked up at runtime: only PortAudio builds with ASIO export the function.
procedure ReadAsioChannelNames(Device: TAudioInputDevice; PaDeviceIndex: TPaDeviceIndex);
var
  GetInputChannelName: TPaAsio_GetInputChannelName;
  Lib: HMODULE;
  ChannelIndex: integer;
  Name: PAnsiChar;
begin
  Lib := GetModuleHandle(PChar(LibName));
  if (Lib = 0) then
    Exit;
  GetInputChannelName := TPaAsio_GetInputChannelName(GetProcAddress(Lib, 'PaAsio_GetInputChannelName'));
  if not Assigned(GetInputChannelName) then
    Exit;

  SetLength(Device.ChannelName, Device.AudioFormat.Channels);
  for ChannelIndex := 0 to High(Device.ChannelName) do
  begin
    Name := nil;
    if (GetInputChannelName(PaDeviceIndex, ChannelIndex, @Name) = paNoError) and (Name <> nil) then
      Device.ChannelName[ChannelIndex] := Trim(ConvertPaStringToUTF8(Name));
    Log.LogStatus('Channel ' + Device.ChannelLabel(ChannelIndex), 'Portaudio.EnumDevices');
  end;
end;
{$IFEND}


{ TPortaudioInputDevice }

{$IFDEF DARWIN}
const
  MAX_DEFAULT_LATENCY = 15 / 1000; // what USB microphones normally have
{$ENDIF}

function TPortaudioInputDevice.DetermineInputLatency(Info: PPaDeviceInfo): TPaTime;
{$IFDEF DARWIN}
var MaxLatency: TPaTime;
{$ENDIF}
begin
  if (Ini.InputDeviceConfig[CfgIndex].Latency <> -1) then
  begin
    // autodetection off -> set user latency
    Result := Ini.InputDeviceConfig[CfgIndex].Latency / 1000
  end
  else
  begin
    // on vista and xp the defaultLowInputLatency may be set to 0 but it works.
    // TODO: correct too low latencies (what is a too low latency, maybe < 10ms?)
    // TODO: retry with input-latency set to 20ms (defaultLowInputLatency might
    //       not be set correctly in OSS)

    // FIXME: according to the portaudio headers defaultHighInputLatency (approx. 40ms) is
    // for robust non-interactive  applications and defaultLowInputLatency (approx. 15ms)
    // for interactive performance.
    // We need defaultLowInputLatency here but this setting is far too buggy. If the callback
    // does not return quickly the stream will be stuck after returning from the callback
    // and the callback will not be called anymore and mic-capturing stops.
    // Audacity (in AudioIO.cpp) uses defaultHighInputLatency if software playthrough is on
    // and even higher latencies (100ms) without playthrough so this should be ok for now.
    //Result := Info^.defaultLowInputLatency;
    Result := Info^.defaultHighInputLatency;

    {$IFDEF DARWIN}
    // On macOS this default follows the buffer the device has at that moment,
    // and looking for the microphones (EnumDevices) may leave it at 100 ms. The
    // voice would then come late, in pieces of 85 ms, until the game restarts.
    // CoreAudio subtracts the fixed device latency before sizing the buffer.
    // Leave 5 ms for callback work above the device's low-latency floor.
    MaxLatency := Info^.defaultLowInputLatency + 5 / 1000;
    if MaxLatency < MAX_DEFAULT_LATENCY then
      MaxLatency := MAX_DEFAULT_LATENCY;
    if Result > MaxLatency then
      Result := MaxLatency;
    {$ENDIF}
  end;
end;

{$IFDEF LINUX}
var
  ALSAExtensionLibrary: TLibHandle;
  ALSAExtensionChecked: boolean;
  PaAlsaGetInputCard: function(Stream: PPaStream; out Card: cint): TPaError; cdecl;

// PortAudio's ALSA hardware descriptors end in (hw:C,D) or (plughw:C,D).
// Arbitrary ALSA aliases do not identify a distinct hardware PCM.
function ALSAHardwareSuffix(const Name: UTF8String; out Card, PCM: integer): integer;
var
  Start, Comma: integer;
  Address, CardText, PCMText: UTF8String;
begin
  Result := 0;
  Start := LastDelimiter('(', Name);
  if (Start < 2) or (Name[Start - 1] <> ' ') or (Name[Length(Name)] <> ')') then Exit;
  Address := Copy(Name, Start + 1, Length(Name) - Start - 1);
  if Copy(Address, 1, 3) = 'hw:' then
    Delete(Address, 1, 3)
  else if Copy(Address, 1, 7) = 'plughw:' then
    Delete(Address, 1, 7)
  else
    Exit;
  Comma := Pos(',', Address);
  if Comma = 0 then Exit;
  CardText := Copy(Address, 1, Comma - 1);
  PCMText := Copy(Address, Comma + 1, MaxInt);
  if TryStrToInt(CardText, Card) and (Card >= 0) and (IntToStr(Card) = CardText) and
     TryStrToInt(PCMText, PCM) and (PCM >= 0) and (IntToStr(PCM) = PCMText) then
    Result := Start - 1;
end;

function ALSACaptureIdentity(Stream: PPaStream; Device: PPaDeviceInfo;
  out Serial, Model, Attachment: UTF8String; out PCM: integer): UTF8String;
var
  Host: PPaHostApiInfo;
  Card: cint;
  DeviceCard, DevicePCM: integer;
begin
  Result := '';
  Serial := '';
  Model := '';
  Attachment := '';
  PCM := -1;
  if Device = nil then Exit;
  Host := Pa_GetHostApiInfo(Device^.hostApi);
  if (Host = nil) or (Host^._type <> paALSA) then Exit;
  if not ALSAExtensionChecked then
  begin
    ALSAExtensionChecked := true;
    ALSAExtensionLibrary := LoadLibrary('libportaudio.so.2');
    if ALSAExtensionLibrary = NilHandle then
      ALSAExtensionLibrary := LoadLibrary(LibName);
    if ALSAExtensionLibrary <> NilHandle then
      @PaAlsaGetInputCard := GetProcedureAddress(ALSAExtensionLibrary,
        'PaAlsa_GetStreamInputCard');
    if not Assigned(PaAlsaGetInputCard) then
      Log.LogInfo('ALSA capture identity unavailable: missing PaAlsa_GetStreamInputCard', 'PortAudio');
  end;
  if not Assigned(PaAlsaGetInputCard) then Exit;
  Card := -1;
  if (PaAlsaGetInputCard(Stream, Card) <> paNoError) or (Card < 0) then Exit;
  Result := USBCaptureIdentity(Card, Serial, Model, Attachment);
  if (ALSAHardwareSuffix(Device^.name, DeviceCard, DevicePCM) <> 0) and (DeviceCard = Card) then
    PCM := DevicePCM;
end;
{$ENDIF}

{$IFDEF DARWIN}
{$linkframework CoreAudio}
function PaMacCore_GetStreamInputDevice(Stream: PPaStream): cuint32; cdecl; external LibName;
{$ENDIF}

{$IF Defined(LINUX) or Defined(DARWIN)}
function VerifiedCaptureIdentity(Stream: PPaStream; Device: PPaDeviceInfo;
  out Serial, Model, Attachment: UTF8String; out PCM: integer): UTF8String;
{$IFDEF DARWIN}
var
  Host: PPaHostApiInfo;
  DeviceID, Size, Alive: UInt32;
  Address: AudioObjectPropertyAddress;
  UID: CFStringRef;
  Buffer: array[0..1023] of AnsiChar;
{$ENDIF}
begin
{$IFDEF LINUX}
  Result := ALSACaptureIdentity(Stream, Device, Serial, Model, Attachment, PCM);
{$ELSE}
  Result := '';
  Serial := '';
  Model := '';
  Attachment := '';
  PCM := -1;
  if Device = nil then Exit;
  Host := Pa_GetHostApiInfo(Device^.hostApi);
  if (Host = nil) or (Host^._type <> paCoreAudio) then Exit;
  DeviceID := PaMacCore_GetStreamInputDevice(Stream);
  if DeviceID = 0 then Exit;
  Address.mScope := kAudioObjectPropertyScopeGlobal;
  Address.mElement := 0;
  Address.mSelector := kAudioDevicePropertyDeviceIsAlive;
  Size := SizeOf(Alive);
  if (AudioObjectGetPropertyData(DeviceID, Address, 0, nil, Size, @Alive) <> 0) or
     (Alive = 0) then Exit;
  Address.mSelector := kAudioDevicePropertyDeviceUID;
  UID := nil;
  Size := SizeOf(UID);
  if (AudioObjectGetPropertyData(DeviceID, Address, 0, nil, Size, @UID) <> 0) or
     (UID = nil) then Exit;
  try
    // A USB UID can encode a port instead of a serial. Use it with the
    // live Core Audio object for a verified match.
    if CFStringGetCString(UID, @Buffer[0], SizeOf(Buffer), kCFStringEncodingUTF8) and
       (Buffer[0] <> #0) then
      Result := IntToStr(DeviceID) + ':' + UTF8String(PAnsiChar(@Buffer[0]));
  finally
    CFRelease(UID);
  end;
{$ENDIF}
end;
{$ENDIF}

{$IF Defined(LINUX) or Defined(DARWIN)}
function CapturePCMsOverlap(First, Second: integer): boolean;
begin
  // An alias with an unknown PCM may refer to the same capture endpoint.
  Result := (First < 0) or (Second < 0) or (First = Second);
end;
{$ENDIF}

function TPortaudioInputDevice.Open(Index: TPaDeviceIndex; AllowTwin: boolean): boolean;
const
  Rates: array[0..1] of double = (44100, 48000);
var
  Rate: double;
  I: integer;
  Error:       TPaError;
  inputParams: TPaStreamParameters;
  deviceInfo:  PPaDeviceInfo;
  StreamInfo : PPaStreamInfo;
{$IF Defined(LINUX) or Defined(DARWIN)}
  Serial, Identity, Model, Attachment: UTF8String;
  PCM: integer;
  Verified: boolean;
{$ENDIF}
begin
  Result := false;

  // get input latency info
  deviceInfo := Pa_GetDeviceInfo(Index);
  if (deviceInfo = nil) or (deviceInfo^.maxInputChannels < AudioFormat.Channels) then Exit;
{$IF Defined(LINUX) or Defined(DARWIN)}
  if not CaptureAvailable(Index, '', '', -1, true) then Exit;
{$ENDIF}

  // set input stream parameters
  with inputParams do
  begin
    device := Index;
    channelCount := AudioFormat.Channels;
    sampleFormat := paInt16;
    suggestedLatency := DetermineInputLatency(deviceInfo);
    hostApiSpecificStreamInfo := nil;
  end;

  if not CaptureWanted then
    Log.LogStatus('Open ' + deviceInfo^.name, 'Portaudio');

  // An unassigned input has only advertised its default rate. Try the
  // same alternatives as TestDevice without starting an extra test stream.
  Rate := AudioFormat.SampleRate;
  for I := -1 to High(Rates) do
  begin
    if I >= 0 then
    begin
      Rate := Rates[I];
      if Rate = AudioFormat.SampleRate then Continue;
    end;
    Error := Pa_OpenStream(RecordStream, @inputParams, nil, Rate,
        paFramesPerBufferUnspecified, paNoFlag, @MicrophoneCallback, pointer(Self));
    if not ListedOnly or (Error <> paInvalidSampleRate) then Break;
  end;
  if (Error <> paNoError) then
  begin
    RecordStream := nil;
    LastError := Pa_GetErrorText(Error);
    if not CaptureWanted then
      Log.LogError('Error opening stream: ' + LastError, 'TPortaudioInputDevice.Open');
    Exit;
  end;

{$IF Defined(LINUX) or Defined(DARWIN)}
  Identity := VerifiedCaptureIdentity(RecordStream, deviceInfo, Serial, Model, Attachment, PCM);
  Verified := (CaptureIdentity <> '') and (Identity = CaptureIdentity);
  if not CapturePCMsOverlap(CapturePCM, PCM) or
     (not Verified and
      (((CaptureIdentity <> '') and not AllowTwin) or
       ((CaptureModel <> '') and (CaptureModel <> Model)))) or
     not CaptureAvailable(Index, Identity, Attachment, PCM, Verified) then
  begin
    Close();
    Exit;
  end;
  if ListedOnly then
  begin
    CaptureIdentity := Identity;
    CaptureModel := Model;
    CapturePCM := PCM;
    CaptureSerial := Serial;
  end;
  ActiveIndex := Index;
  ActiveIdentity := Identity;
  {$IFDEF LINUX}
  CaptureEndpoint := Identity;
  {$ELSE}
  // Keep the live ID for attachment checks. Only the CoreAudio UID
  // following the first colon is stable across launches.
  CaptureAttachment := Identity;
  CaptureEndpoint := Copy(Identity, Pos(':', Identity) + 1, MaxInt);
  {$ENDIF}
  ActiveAttachment := Attachment;
  ActivePCM := PCM;
{$ENDIF}
  StreamInfo := Pa_GetStreamInfo(RecordStream);
  if ListedOnly then
  begin
    if (StreamInfo <> nil) and (StreamInfo^.sampleRate > 0) then Rate := StreamInfo^.sampleRate;
    if Rate <> AudioFormat.SampleRate then
    begin
      // The preview and player buffers copied the advertised rate before Start.
      AudioFormat.SampleRate := Rate;
      for I := 0 to High(CaptureChannel) do
        if Assigned(CaptureChannel[I]) then LinkCaptureBuffer(I, CaptureChannel[I]);
    end;
    ListedOnly := false;
  end;
  if (StreamInfo <> nil) then
    Log.LogStatus('Latency of ' + deviceInfo^.name + ': ' +
                  floatToStr(StreamInfo^.inputLatency * 1000) +
                  'ms (requested: ' +
                  floatToStr(inputParams.suggestedLatency * 1000) +
                  'ms)', 'Portaudio');


  Result := true;
end;

function TPortaudioInputDevice.Start(): boolean;
begin
  // recording already started -> stop first
  if (RecordStream <> nil) then
    Stop();

  CaptureWanted := false;
  Result := StartDevice(PaDeviceIndex, false);
  NextRetry := GetTickCount64 + 1000;
{$IFDEF MSWINDOWS}
  // ASIO drivers may block when opened and only support one active interface.
  CaptureWanted := IsWasapi;
{$ELSE}
  CaptureWanted := true;
{$ENDIF}
end;

function TPortaudioInputDevice.StartDevice(Index: TPaDeviceIndex; AllowTwin: boolean): boolean;
var
  Error: TPaError;
begin
  Result := false;
  if not Open(Index, AllowTwin) then Exit;

  // start capture
  Error := Pa_StartStream(RecordStream);
  if (Error <> paNoError) then
  begin
    LastError := Pa_GetErrorText(Error);
    if not CaptureWanted then
      Log.LogError('Error starting stream: ' + LastError, 'TPortaudioInputDevice.Start');
    Close();
    RecordStream := nil;
    Exit;
  end;

  Result := true;
end;

function TPortaudioInputDevice.Stop(): boolean;
var
  Error: TPaError;
begin
  CaptureWanted := false;
  Result := false;

  if (RecordStream = nil) then
    Exit;

  // Note: do NOT call Pa_StopStream here!
  // It gets stuck on devices with non-working callback as Pa_StopStream
  // waits until all buffers have been handled (which never occurs in that case).
  Error := Pa_AbortStream(RecordStream);
  // A dropped input may already have stopped before CheckCapture runs.
  if (Error <> paNoError) and (Error <> paStreamIsStopped) then
  begin
    Log.LogError('Pa_AbortStream: ' + Pa_GetErrorText(Error), 'TPortaudioInputDevice.Stop');
  end;

  Result := Close();
end;

function TPortaudioInputDevice.Close(): boolean;
var
  Error: TPaError;
begin
  Error := Pa_CloseStream(RecordStream);
  if (Error <> paNoError) then
  begin
    Log.LogError('Pa_CloseStream: ' + Pa_GetErrorText(Error), 'TPortaudioInputDevice.Close');
    Result := false;
  end
  else
  begin
    Result := true;
  end;

  RecordStream := nil;
end;

{$IF Defined(LINUX) or Defined(DARWIN)}
function TPortaudioInputDevice.CaptureAvailable(Index: TPaDeviceIndex;
  const Identity, Attachment: UTF8String; PCM: integer; Verified: boolean): boolean;
var
  Device: TAudioInputDevice;
  Other: TPortaudioInputDevice;
begin
  for Device in AudioInputProcessor.DeviceList do
    if (Device <> Self) and (Device is TPortaudioInputDevice) then
    begin
      Other := TPortaudioInputDevice(Device);
      if (Other.RecordStream <> nil) and
         ((Other.ActiveIndex = Index) or
          (CapturePCMsOverlap(Other.ActivePCM, PCM) and
           (((Identity <> '') and (Other.ActiveIdentity = Identity)) or
            ((Attachment <> '') and (Other.ActiveAttachment = Attachment))))) then Exit(false);
      if not Verified and Other.CaptureWanted and
         ((Other.PaDeviceIndex = Index) or
          ((Identity <> '') and (Other.CaptureIdentity = Identity) and
           CapturePCMsOverlap(Other.CapturePCM, PCM))) then Exit(false);
    end;
  Result := true;
end;

function CaptureName(Info: PPaDeviceInfo): UTF8String;
{$IFDEF LINUX}
var
  Suffix, Card, PCM: integer;
{$ENDIF}
begin
  Result := ConvertPaStringToUTF8(Info^.name);
{$IFDEF LINUX}
  Suffix := ALSAHardwareSuffix(Result, Card, PCM);
  if Suffix > 0 then SetLength(Result, Suffix - 1);
{$ENDIF}
end;

function TPortaudioInputDevice.Reopen(): boolean;
var
  Original, Candidate: PPaDeviceInfo;
  Index, Pass: integer;
  AllowTwin: boolean;
begin
  Result := false;
  // A failed first open gave us no identity. Do not retry on a twin.
  if ListedOnly then Exit(StartDevice(PaDeviceIndex, false));
  Original := Pa_GetDeviceInfo(PaDeviceIndex);
  if Original = nil then Exit;
  // PortAudio exposes a snapshot. Try the original index first in each pass,
  // then consider the other entries with the same name in that host API.
  for Pass := 0 to Ord(CaptureIdentity <> '') do
  begin
    AllowTwin := Pass > 0;
    if StartDevice(PaDeviceIndex, AllowTwin) then Exit(true);
    for Index := 0 to Pa_GetDeviceCount() - 1 do
    begin
      if Index = PaDeviceIndex then Continue;
      Candidate := Pa_GetDeviceInfo(Index);
      if (Candidate <> nil) and (Candidate^.hostApi = Original^.hostApi) and
         (CaptureName(Candidate) = CaptureName(Original)) and
         StartDevice(Index, AllowTwin) then Exit(true);
    end;
  end;
end;
{$ENDIF}

procedure TPortaudioInputDevice.CheckCapture(Now: System.QWord);
begin
  if not CaptureWanted then Exit;
{$IFDEF MSWINDOWS}
  if Now < NextRetry then Exit;
{$ENDIF}
  if RecordStream <> nil then
  begin
    if (Pa_IsStreamActive(RecordStream) = 1)
       {$IFDEF LINUX}
       and ((Now < NextRetry) or (ActiveAttachment = '') or USBInstanceAttached(ActiveAttachment))
       {$ENDIF}
       then
    begin
      if Now >= NextRetry then NextRetry := Now + 1000;
      Exit;
    end;
    Stop();
    CaptureWanted := true;
    ResetCaptureAnalysis;
    Log.LogStatus('Input interrupted: "' + Name + '"', 'PortAudio');
  end;
  if Now < NextRetry then Exit;
  NextRetry := Now + 1000;
{$IF Defined(LINUX) or Defined(DARWIN)}
  if Reopen() then
{$ELSE}
  // Keep the original WASAPI endpoint. A same-name device may be another singer's.
  if StartDevice(PaDeviceIndex, false) then
{$ENDIF}
    Log.LogStatus('Input reopened: "' + Name + '"', 'PortAudio');
end;


{ TAudioInput_Portaudio }

function TAudioInput_Portaudio.GetName: String;
begin
  result := 'Portaudio';
end;

function TAudioInput_Portaudio.EnumDevices(): boolean;
var
  i:            integer;
  deviceName:   UTF8String;
  paApiIndex:   TPaHostApiIndex;
  paApiInfo:    PPaHostApiInfo;
  paDeviceIndex:TPaDeviceIndex;
  paDeviceInfo: PPaDeviceInfo;
  channelCnt:   integer;
  deviceIndex:  integer;
  Action:       TInputScanAction;
  err:          TPaError;
  errMsg:       string;
  paDevice:     TPortaudioInputDevice;
  inputParams:  TPaStreamParameters;
  stream:       PPaStream;
  streamInfo:   PPaStreamInfo;
  sampleRate:   double;
  latency:      TPaTime;
  unifiedDeviceName: UTF8String;
  {$IF Defined(LINUX) or Defined(DARWIN)}
  Attachment:   UTF8String;
  {$ENDIF}
const
  MIN_TEST_LATENCY = 100 / 1000; // min. test latency of 100 ms to avoid removal of working devices

  procedure AddDevice;
  begin
    paDevice.AudioFormat := TAudioFormatInfo.Create(channelCnt, sampleRate, asfS16);
    SetLength(paDevice.CaptureChannel, channelCnt);
    {$IFDEF MSWINDOWS}
    paDevice.IsWasapi := HostApiType = paWASAPI;
    if HostApiType = paASIO then ReadAsioChannelNames(paDevice, paDeviceIndex);
    {$ENDIF}
    AudioInputProcessor.DeviceList[deviceIndex] := paDevice;
    Inc(deviceIndex);
    Log.LogStatus('InputDevice "' + paDevice.Name + '"@' + IntToStr(channelCnt) +
      'x' + FloatToStr(sampleRate) + 'Hz', 'Portaudio.EnumDevices');
  end;

begin
  Result := false;

  // use exactly the host API the user selected, never silently another one
  paApiIndex := Pa_HostApiTypeIdToHostApiIndex(HostApiType);
  if (paApiIndex < 0) then
  begin
    LastError := Language.Translate('AUDIO_INPUT_ERROR_HOSTAPI_MISSING');
    Log.LogError('PortAudio host API ' + IntToStr(HostApiType) +
        ' is not available in this PortAudio library', 'TAudioInput_Portaudio.EnumDevices');
    Exit;
  end;

  paApiInfo := Pa_GetHostApiInfo(paApiIndex);

  deviceIndex := 0;

  // init array-size to max. input-devices count
  SetLength(AudioInputProcessor.DeviceList, paApiInfo^.deviceCount);
  for i:= 0 to High(AudioInputProcessor.DeviceList) do
  begin
    // convert API-specific device-index to global index
    paDeviceIndex := Pa_HostApiDeviceIndexToDeviceIndex(paApiIndex, i);
    paDeviceInfo := Pa_GetDeviceInfo(paDeviceIndex);

    if paDeviceInfo = nil then Continue;
    channelCnt := paDeviceInfo^.maxInputChannels;

    // current device is no input device -> skip
    if (channelCnt <= 0) or (channelCnt > High(byte)) then
      continue;

    // workaround for https://github.com/alsa-project/alsa-plugins/issues/13
    if CompareStr(paDeviceInfo^.name, 'vdownmix') = 0 then
    begin
      Log.LogWarn('Skipping vdownmix device because of alsa-plugins Github issue 13', 'Portaudio.EnumDevices');
      continue;
    end;

    // Pa_Initialize has already probed installed ASIO drivers, even for
    // WASAPI. Excluding ASIO4ALL here prevents opening a recording stream
    // that would take over the sound card and silence playback.
    if (HostApiType = paASIO) and (Pos('ASIO4ALL', UpperCase(string(paDeviceInfo^.name))) = 1) then
    begin
      Log.LogWarn('Skipping "' + paDeviceInfo^.name + '", it blocks the sound output while recording. Use WASAPI instead', 'Portaudio.EnumDevices');
      continue;
    end;

    // retrieve device-name before running expensive tests
    deviceName := ConvertPaStringToUTF8(paDeviceInfo^.name);
    unifiedDeviceName := UnifyDeviceName(deviceName, i);
    Action := ScanAction(unifiedDeviceName);
    if Action = isaSkip then Continue;

    paDevice := TPortaudioInputDevice.Create();
    paDevice.Name := unifiedDeviceName;
    paDevice.PaDeviceIndex := paDeviceIndex;
    sampleRate := paDeviceInfo^.defaultSampleRate;
    if Action = isaList then
    begin
      // TestDevice itself starts a stream. Use only host metadata until
      // this input is selected for preview or assigned to a player.
      paDevice.ListedOnly := true;
      {$IF Defined(LINUX) or Defined(DARWIN)}
      paDevice.CapturePCM := -1;
      {$ENDIF}
      if sampleRate <= 0 then sampleRate := 44100;
      AddDevice;
      Continue;
    end;

    // use a stable (high) latency so we do not remove working devices
    if (paDeviceInfo^.defaultHighInputLatency > MIN_TEST_LATENCY) then
      latency := paDeviceInfo^.defaultHighInputLatency
    else
      latency := MIN_TEST_LATENCY;

    // setup desired input parameters
    with inputParams do
    begin
      device := paDeviceIndex;
      channelCount := channelCnt;
      sampleFormat := paInt16;
      suggestedLatency := latency;
      hostApiSpecificStreamInfo := nil;
    end;

    // check souncard and adjust sample-rate
    if (not AudioCore.TestDevice(@inputParams, nil, sampleRate)) then
    begin
      // ignore device if it does not work
      Log.LogError('Device "'+paDevice.Name+'" does not work',
                   'TAudioInput_Portaudio.EnumDevices');
      paDevice.Free();
      continue;
    end;

    // open device for further info
    err := Pa_OpenStream(stream, @inputParams, nil, sampleRate,
        paFramesPerBufferUnspecified, paNoFlag, @MicrophoneTestCallback, nil);
    if (err <> paNoError) then
    begin
      // unable to open device -> skip
      errMsg := Pa_GetErrorText(err);
      Log.LogError('Device error: "'+ deviceName +'" ('+ errMsg +')',
                   'TAudioInput_Portaudio.EnumDevices');
      paDevice.Free();
      continue;
    end;

    // adjust sample-rate (might be changed by portaudio)
    streamInfo := Pa_GetStreamInfo(stream);
    if (streamInfo <> nil) then
    begin
      if (sampleRate <> streamInfo^.sampleRate) then
      begin
        Log.LogStatus('Portaudio changed Samplerate from ' + FloatToStr(sampleRate) +
            ' to ' + FloatToStr(streamInfo^.sampleRate),
            'TAudioInput_Portaudio.InitializeRecord');
        sampleRate := streamInfo^.sampleRate;
      end;
    end;
    
{$IF Defined(LINUX) or Defined(DARWIN)}
    paDevice.CaptureIdentity := VerifiedCaptureIdentity(stream, paDeviceInfo,
      paDevice.CaptureSerial, paDevice.CaptureModel, Attachment, paDevice.CapturePCM);
{$ENDIF}
    Pa_CloseStream(stream);
    AddDevice;
  end;

  // adjust size to actual input-device count
  SetLength(AudioInputProcessor.DeviceList, deviceIndex);

  Log.LogStatus('#Input-Devices: ' + inttostr(deviceIndex), 'Portaudio');

  Result := true;
end;

{$IF Defined(MSWINDOWS) or (Defined(UNIX) and not Defined(DARWIN))}
{**
 * True if the loaded PortAudio library contains a host API. Each host API
 * exports its own Pa<Api>_* functions, so this needs no Pa_Initialize (which
 * would load every ASIO driver). E.g. the AppImage's PortAudio has no JACK.
 * If the library cannot be inspected, the host API is assumed to be there.
 *}
function HostApiInLibrary(const Symbol: AnsiString): boolean;
{$IF Defined(MSWINDOWS)}
var
  Lib: HMODULE;
begin
  Lib := GetModuleHandle(PChar(LibName));
  Result := (Lib = 0) or (GetProcAddress(Lib, 'Pa_Initialize') = nil) or
      (GetProcAddress(Lib, PAnsiChar(Symbol)) <> nil);
end;
{$ELSE}
var
  Lib: Pointer;
begin
  // the program's handle also finds the symbols of its libraries
  Lib := dlopen(nil, RTLD_LAZY);
  if (Lib = nil) then
  begin
    Result := true;
    Exit;
  end;
  Result := (dlsym(Lib, 'Pa_Initialize') = nil) or (dlsym(Lib, PAnsiChar(Symbol)) <> nil);
  dlclose(Lib);
end;
{$IFEND}

procedure AddIfInLibrary(var Ids: TAudioInputBackendIds; const Id: UTF8String; const Symbol: AnsiString);
begin
  if HostApiInLibrary(Symbol) then
  begin
    SetLength(Ids, Length(Ids)+1);
    Ids[High(Ids)] := Id;
  end
  else
    Log.LogStatus('PortAudio library has no ' + Id + ', not offered', 'PortAudio');
end;
{$IFEND}

function TAudioInput_Portaudio.GetBackendIds(): TAudioInputBackendIds;
begin
  // Listing choices only checks exports. Starting any PortAudio backend
  // initializes all host APIs in the library, including ASIO on Windows.
  Result := nil;
{$IF Defined(MSWINDOWS)}
  AddIfInLibrary(Result, AUDIO_INPUT_PORTAUDIO_WASAPI, 'PaWasapi_GetFramesPerHostBuffer');
  AddIfInLibrary(Result, AUDIO_INPUT_PORTAUDIO_ASIO, 'PaAsio_ShowControlPanel');
{$ELSEIF Defined(DARWIN)}
  SetLength(Result, 1);
  Result[0] := AUDIO_INPUT_PORTAUDIO_COREAUDIO;
{$ELSEIF Defined(UNIX)}
  AddIfInLibrary(Result, AUDIO_INPUT_PORTAUDIO_ALSA, 'PaAlsa_EnableRealtimeScheduling');
  AddIfInLibrary(Result, AUDIO_INPUT_PORTAUDIO_JACK, 'PaJack_SetClientName');
{$IFEND}
end;

function HostApiTypeOf(const Id: UTF8String; out HostApi: TPaHostApiTypeId): boolean;
begin
  Result := true;
  if (Id = AUDIO_INPUT_PORTAUDIO_WASAPI) then
    HostApi := paWASAPI
  else if (Id = AUDIO_INPUT_PORTAUDIO_ASIO) then
    HostApi := paASIO
  else if (Id = AUDIO_INPUT_PORTAUDIO_ALSA) then
    HostApi := paALSA
  else if (Id = AUDIO_INPUT_PORTAUDIO_JACK) then
    HostApi := paJACK
  else if (Id = AUDIO_INPUT_PORTAUDIO_COREAUDIO) then
    HostApi := paCoreAudio
  else
    Result := false;
end;

function TAudioInput_Portaudio.SelectBackend(const Id: UTF8String): boolean;
begin
  Result := HostApiTypeOf(Id, HostApiType);
end;

function TAudioInput_Portaudio.BackendKnownUnavailable(const Id: UTF8String; out Reason: UTF8String): boolean;
var
  HostApi: TPaHostApiTypeId;
begin
  Reason := '';
  Result := false;
  // Only while PortAudio runs (for another host API) its host API list is
  // known. Starting PortAudio just to check would e.g. load every ASIO driver.
  if not Initialized or not HostApiTypeOf(Id, HostApi) then
    Exit;
  if (Pa_HostApiTypeIdToHostApiIndex(HostApi) < 0) then
  begin
    Reason := Language.Translate('AUDIO_INPUT_ERROR_HOSTAPI_MISSING');
    Result := true;
  end;
end;

function TAudioInput_Portaudio.InitializeRecord(ScanMode: TAudioInputScanMode): boolean;
begin
  Result := false;
  LastError := '';
  AudioCore := TAudioCore_Portaudio.GetInstance();

  // initialize portaudio
  if (not AudioCore.Initialize()) then
  begin
    LastError := AudioCore.LastErrorText;
    Exit;
  end;
  Initialized := true;
  PrepareDeviceScan(ScanMode);
  Result := EnumDevices();
end;

function TAudioInput_Portaudio.FinalizeRecord: boolean;
begin
  CaptureStop;
  // FinalizeMedia finalizes every input module, also ones never initialized
  if Initialized and assigned(AudioCore) then
     AudioCore.Terminate();
  Initialized := false;
  Result := inherited FinalizeRecord();
end;

{*
 * Portaudio input capture callback.
 *}
function MicrophoneCallback(input: pointer; output: pointer; frameCount: culong;
      timeInfo: PPaStreamCallbackTimeInfo; statusFlags: TPaStreamCallbackFlags;
      inputDevice: TAudioInputDevice): cint; cdecl;
var
  AudioFormat:             TAudioFormatInfo;
begin
  AudioFormat := inputDevice.AudioFormat;
  AudioInputProcessor.HandleMicrophoneData(input, frameCount * AudioFormat.FrameSize, inputDevice);
  result := paContinue;
end;

{*
 * Portaudio test capture callback.
 *}
function MicrophoneTestCallback(input: pointer; output: pointer; frameCount: culong;
      timeInfo: PPaStreamCallbackTimeInfo; statusFlags: TPaStreamCallbackFlags;
      inputDevice: pointer): cint; cdecl;
begin
  // this callback is called only once
  result := paAbort;
end;

initialization
  MediaManager.add(TAudioInput_Portaudio.Create);

end.
