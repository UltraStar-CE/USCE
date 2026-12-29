program input_config_test;
{$mode Delphi}{$H+}
{$I switches.inc}
uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, IniFiles, UIni, ULog, UMusic, UPath;

type
  TTestIni = class(TIni);

procedure Check(OK: boolean; const MessageText: string);
begin
  if not OK then raise Exception.Create(MessageText);
end;

procedure TestRecordingConfig(const FileName: string);
var
  Config: TMemIniFile;
  Expected: UTF8String;
begin
  Ini.FileName := Path(UTF8String(FileName));
  Config := TMemIniFile.Create(FileName);
  try
    TTestIni(Ini).LoadInputDeviceCfg(Config);
    Check(Ini.AudioInput = AUDIO_INPUT_SDL, 'Fresh installs must use SDL');
    Ini.SelectInputBackendConfig(AUDIO_INPUT_SDL);
    Ini.MicDelay := 60;
    Ini.SelectInputBackendConfig(AUDIO_INPUT_PORTAUDIO_ALSA);
    Check(Ini.MicDelay = 60, 'An unused ALSA driver must inherit the current delay');
    Ini.SelectInputBackendConfig(AUDIO_INPUT_PORTAUDIO_COREAUDIO);
    Check(Ini.MicDelay = 60, 'An unused CoreAudio driver must inherit the current delay');
    Ini.SelectInputBackendConfig(AUDIO_INPUT_SDL);
    Config.WriteString('Record', 'DeviceName[1]', 'USB mic');
    Config.WriteInteger('Record', 'Channel2[1]', 3);
    Config.UpdateFile;
    TTestIni(Ini).LoadInputDeviceCfg(Config);
  finally
    Config.Free;
  end;
{$IF Defined(USCE_APPIMAGE) or not Defined(UsePortaudioInput) or Defined(MSWINDOWS)}
  Expected := AUDIO_INPUT_SDL;
{$ELSEIF Defined(DARWIN)}
  Expected := AUDIO_INPUT_PORTAUDIO_COREAUDIO;
{$ELSE}
  Expected := AUDIO_INPUT_PORTAUDIO_ALSA;
{$IFEND}
  Check(Ini.AudioInput = Expected, 'Wrong legacy input driver: ' + Ini.AudioInput);
  Ini.SaveRecordingAssignments; // Startup saves before the first device scan.
  // Force a timestamp change even on filesystems with coarse resolution.
  Check(FileSetDate(FileName, DateTimeToFileDate(Now - 1)) = 0, 'Could not set config timestamp');
  Ini.LastReadNames := FileAge(FileName);
  Ini.LastReadDelays := Ini.LastReadNames;
  Ini.SetPendingAudioInput(Expected);
  Check((Ini.LastReadNames = FileAge(FileName)) and (Ini.LastReadDelays = FileAge(FileName)),
    'Driver guard triggered a spurious names or delays reload');
  Ini.LastReadNames := 0;
  Ini.LastReadDelays := 0;
  Ini.SetPendingAudioInput('');
  Ini.SaveRecordingAssignments;
  Check((Ini.LastReadNames = 0) and (Ini.LastReadDelays = 0),
    'Recording writes hid pending external changes');
  Config := TMemIniFile.Create(FileName);
  try
    Check(Config.ReadInteger('Record', 'ConfigVersion', 0) = 2, 'Migration was not saved');
    Check(Config.ReadInteger('Record', 'Channel2[1]', 0) = 3, 'Legacy assignment lost');
    TTestIni(Ini).LoadInputDeviceCfg(Config);
    Ini.SelectInputBackendConfig(Ini.AudioInput);
    Check((Ini.AudioInput = Expected) and (Length(Ini.InputDeviceConfig) = 1) and
      (Ini.InputDeviceConfig[0].Name = 'USB mic') and
      (Ini.InputDeviceConfig[0].ChannelToPlayerMap[1] = 3), 'Migrated assignment lost');

    Config.WriteInteger('Record', 'ConfigVersion', 3);
    Config.WriteString('Record', 'PendingAudioInput', 'Other');
    Config.WriteString('Record.Other', 'CustomSetting', 'keep');
    Config.WriteString('Record.' + Expected, 'CustomSetting', 'keep');
    Config.UpdateFile;
    TTestIni(Ini).LoadInputDeviceCfg(Config);
  finally
    Config.Free;
  end;
  Ini.SaveRecordingAssignments;
  Ini.SetPendingAudioInput('');
  Config := TMemIniFile.Create(FileName);
  try
    Check((Config.ReadInteger('Record', 'ConfigVersion', 0) = 3) and
      (Config.ReadString('Record', 'PendingAudioInput', '') = 'Other') and
      (Config.ReadString('Record.Other', 'CustomSetting', '') = 'keep') and
      (Config.ReadString('Record.' + Expected, 'CustomSetting', '') = 'keep'),
      'Overwrote newer recording settings');
  finally
    Config.Free;
  end;
end;

var FileName: string;
begin
  Log := TLog.Create;
  Ini := TTestIni.Create;
  FileName := GetTempFileName(GetCurrentDir, 'mic');
  try
    TestRecordingConfig(FileName);
    Ini.RememberMicDelay('Ssession', 65);
    Ini.RememberMicDelay('Mdevice', 35);
    Ini.RememberMicDelay('Pbrowser', 195);
    Check(Ini.KnownMicDelay('Ssession') = 65, 'Remember anonymous mics within a launch');
    FreeAndNil(Ini);
    Ini := TTestIni.Create;
    Ini.FileName := Path(UTF8String(FileName));
    Check(Ini.KnownMicDelay('Ssession') = -1, 'Do not persist anonymous mic identity');
    Check(Ini.KnownMicDelay('Mdevice') = 35, 'Remember stable endpoints across launches');
    Check(Ini.KnownMicDelay('Pbrowser') = 195, 'Remember browser prior separately');
  finally
    DeleteFile(FileName);
    FreeAndNil(Ini);
    FreeAndNil(Log);
  end;
  WriteLn('PASS: recording config migration and newer settings preservation');
end.
