program input_roster_test;
{$mode Delphi}{$H+}
uses {$IFDEF UNIX}cthreads,{$ENDIF}SysUtils, UIni, ULog, UMusic, URecord, URemoteInput, UPhoneAudio;
type TTestDevice = class(TAudioInputDevice)
  Working: boolean;
  function Start: boolean; override;
  function Stop: boolean; override;
end;
function TTestDevice.Start: boolean;
begin Result := Working; end;
function TTestDevice.Stop: boolean;
begin Result := true; end;
procedure ExpectCount(Expected: integer; LocalCount: integer = IMaxPlayerCount;
  ExpectedSlots: cardinal = High(cardinal));
var Actual: integer; Slots: cardinal;
begin
  Actual := AudioInputProcessor.ConfiguredPlayerCount(LocalCount, Slots);
  if Actual <> Expected then
    raise Exception.CreateFmt('Expected %d players, got %d', [Expected, Actual]);
  if (ExpectedSlots <> High(cardinal)) and (Slots <> ExpectedSlots) then
    raise Exception.CreateFmt('Expected slot mask %d, got %d', [ExpectedSlots, Slots]);
end;
var Device: TTestDevice;
    Input: TAudioInputBase;
    Key: string;
begin
  Ini := TIni.Create;
  RemoteInputProcessor.Clear;
  ExpectCount(0);
  Ini.SlotDelay[0] := 24;
  Ini.SlotDelay[1] := -18;
  RemoteInputProcessor.AssignPlayerSlot(0, 'one', 'controller', 1, 31);
  if RemoteInputProcessor.AssignedMicDelayMs(0) <> 31 then
    raise Exception.Create('Assigned phone delay is unavailable');
  ExpectCount(1);
  RemoteInputProcessor.ClearPlayerSlot(0);
  RemoteInputProcessor.AssignPlayerSlot(1, 'one', 'controller', 2, 31, 'saved-mic');
  RemoteInputProcessor.SetPlayerDelayMs(1, -7);
  if (RemoteInputProcessor.AssignedMicDelayMs(0) <> 0) or
    (RemoteInputProcessor.AssignedMicDelayMs(1) <> -7) or
    (Ini.SlotDelay[0] <> 24) or (Ini.SlotDelay[1] <> -18) then
    raise Exception.Create('Moving or adjusting a phone changed a slot delay');
  ExpectCount(2);
  RemoteInputProcessor.AssignPlayerSlot(1, 'one', 'controller', 2, -7);
  ExpectCount(2);
  if RemoteInputProcessor.AssignedPlayerId(1, true) <> 'saved-mic' then
    raise Exception.Create('Roster refresh changed the microphone calibration identity');
  Ini.SelectInputBackendConfig('SDL');
  SetLength(Ini.InputDeviceConfig, 1);
  SetLength(Ini.InputDeviceConfig[0].ChannelToPlayerMap, 1);
  Ini.InputDeviceConfig[0].ChannelToPlayerMap[0] := 7;
  Device := TTestDevice.Create;
  Device.CfgIndex := 0;
  SetLength(Device.CaptureChannel, 2);
  SetLength(Device.ChannelName, 2);
  Device.ChannelName[1] := 'Mic B';
  if (Device.ChannelLabel(0) <> '1') or (Device.ChannelLabel(1) <> '2: Mic B') or
     (Device.ChannelLabel(2) <> '3') then
    raise Exception.Create('Driver names must preserve the one-based channel number');
  Ini.InputDeviceConfig[0].Name := 'USB mic';
  Ini.MicDelay := 120;
  Ini.SelectInputBackendConfig('PortAudio.ALSA');
  if Length(Ini.InputDeviceConfig) <> 0 then raise Exception.Create('New backend has stale devices');
  SetLength(Ini.InputDeviceConfig, 1);
  if not Ini.FindInputDeviceConfigInOtherBackends('USB mic', Ini.InputDeviceConfig[0]) then
    raise Exception.Create('Missing seed for the same microphone');
  Ini.InputDeviceConfig[0].ChannelToPlayerMap[0] := 3;
  Ini.MicDelay := 90;
  Ini.SelectInputBackendConfig('SDL');
  if (Ini.MicDelay <> 120) or (Ini.InputDeviceConfig[0].ChannelToPlayerMap[0] <> 7) then
    raise Exception.Create('Switching overwrote the original backend');
  Ini.SelectInputBackendConfig('PortAudio.ALSA');
  if (Ini.MicDelay <> 90) or (Ini.InputDeviceConfig[0].ChannelToPlayerMap[0] <> 3) or
     (Ini.SlotDelay[0] <> 24) or (RemoteInputProcessor.AssignedPlayerId(1) <> 'one') then
    raise Exception.Create('Switching lost backend settings, slot timing or a phone');
  Ini.SelectInputBackendConfig('SDL');
  SetLength(AudioInputProcessor.DeviceList, 1);
  AudioInputProcessor.DeviceList[0] := Device;
  ExpectCount(7);
  ExpectCount(2, 1); // The configured local slot 7 is beyond the selection.
  RemoteInputProcessor.Clear;
  ExpectCount(7);
  ExpectCount(0, 1);
  Ini.InputDeviceConfig[0].ChannelToPlayerMap[0] := IMaxPlayerCount;
  ExpectCount(IMaxPlayerCount);
  SetLength(Ini.InputDeviceConfig[0].ChannelToPlayerMap, 2);
  Ini.InputDeviceConfig[0].ChannelToPlayerMap[0] := 1;
  Ini.InputDeviceConfig[0].ChannelToPlayerMap[1] := 2;
  RemoteInputProcessor.AssignPlayerSlot(2, 'three', 'controller', 3, 0);
  ExpectCount(3, 1, 5); // The second local mic must not fill slot 2.
  ExpectCount(3, 0, 4);
  RemoteInputProcessor.Clear;
  ExpectCount(1, 1, 1);
  SetLength(Ini.InputDeviceConfig[0].ChannelToPlayerMap, 1);
  Ini.InputDeviceConfig[0].ChannelToPlayerMap[0] := 0;
  ExpectCount(0);
  if ParamStr(1) <> '' then
  begin
    if not PhoneAudio.Start('ipc://', '', ParamStr(1)) then raise Exception.Create(PhoneAudio.LastError);
    UpdatePhoneAudio; // Polling the full local-player array must also work above remote slot 12.
    ExpectCount(0); // Enabling the receiver must never invent a local microphone.
    PhoneAudio.Stop;
  end;
  // The missing SDL mic still owns slot 3. Seed only the free slot from ALSA.
  Ini.InputDeviceConfig[0].Name := 'Disconnected mic';
  Ini.InputDeviceConfig[0].ChannelToPlayerMap[0] := 3;
  Ini.SelectInputBackendConfig('PortAudio.ALSA');
  SetLength(Ini.InputDeviceConfig[0].ChannelToPlayerMap, 2);
  Ini.InputDeviceConfig[0].ChannelToPlayerMap[1] := 4;
  Ini.SelectInputBackendConfig('SDL');
  Device.Name := 'USB mic';
  Device.AudioFormat := TAudioFormatInfo.Create(2, 48000, asfS16);
  Log := TLog.Create;
  AudioInputProcessor.UpdateInputDeviceConfig;
  FreeAndNil(Log);
  if (Ini.InputDeviceConfig[0].ChannelToPlayerMap[0] <> 3) or
     (Ini.InputDeviceConfig[Device.CfgIndex].ChannelToPlayerMap[0] <> CHANNEL_OFF) or
     (Ini.InputDeviceConfig[Device.CfgIndex].ChannelToPlayerMap[1] <> 4) then
    raise Exception.Create('Seeding must reserve offline slots and still copy free slots');
  Log := TLog.Create;
  Input := TAudioInputBase.Create;
  Ini.InputDeviceConfig[Device.CfgIndex].ChannelToPlayerMap[0] := 1;
  Device.CaptureEndpoint := 'test-input';
  RemoteInputProcessor.Clear;
  SetCalibrationOutput('wired');
  Input.CaptureStart(1);
  if AudioInputProcessor.MissingMicDelays(1) <> 0 then
    raise Exception.Create('Failed input must not block calibration');
  Input.CaptureStop;
  Device.Working := true;
  Input.CaptureStart(1);
  if AudioInputProcessor.MissingMicDelays(1) <> 1 then
    raise Exception.Create('Recovered input must be available for calibration');
  Key := AudioInputProcessor.PhysicalMicKey(0);
  AudioInputProcessor.SkipMicDelays(1);
  if (AudioInputProcessor.MissingMicDelays(1) <> 0) or (Ini.KnownMicDelay(Key) >= 0) or
     (Ini.SlotDelay[0] <> 24) or (Ini.MicDelay <> 120) then
    raise Exception.Create('Skipping calibration must leave manual delays untouched');
  SetCalibrationOutput('headphones');
  if AudioInputProcessor.MissingMicDelays(1) <> 1 then
    raise Exception.Create('A skipped route cannot exempt a different route');
  SetCalibrationOutput('wired');
  Ini.RememberMicDelay(Key, 35);
  if AudioInputProcessor.MissingMicDelays(1) <> 0 then
    raise Exception.Create('Same playback endpoint should keep its measurement');
  SetCalibrationOutput('bluetooth');
  if (AudioInputProcessor.Sound[0].PhysicalDelayMs >= 0) or
     (AudioInputProcessor.MissingMicDelays(1) <> 1) then
    raise Exception.Create('Changed playback endpoint reused the old delay');
  SetCalibrationOutput('');
  Key := AudioInputProcessor.PhysicalMicKey(0);
  SetCalibrationOutput('');
  if (Key[1] <> 'S') or (Key = AudioInputProcessor.PhysicalMicKey(0)) then
    raise Exception.Create('Unknown endpoints must be scoped to one open output');
  Input.CaptureStop;
  Input.Free;
  FreeAndNil(Log);
  SetLength(AudioInputProcessor.DeviceList, 0);
  Device.Free;
  Ini.Free;
  Ini := nil;
  WriteLn('PASS: zero inputs, remote slots, sparse local slots, local limits, disconnects and full-array polling');
end.
