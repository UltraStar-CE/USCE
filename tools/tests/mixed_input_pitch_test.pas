program mixed_input_pitch_test;

{$MODE Delphi}{$H+}

uses
  {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  SysUtils, Math, Base64, UIni, UMusic, UParty, URecord, UPhoneAudio, URemoteInput, UNote;

type
  TSimulatedUsb = class(TAudioInputDevice)
    function Start: boolean; override;
    function Stop: boolean; override;
  end;
  TSimulatedCapture = class(TAudioInputBase)
    function GetName: string; override;
    function InitializeRecord(ScanMode: TAudioInputScanMode): boolean; override;
  end;

function TSimulatedCapture.GetName: string;
begin
  Result := 'simulated USB';
end;

function TSimulatedCapture.InitializeRecord(ScanMode: TAudioInputScanMode): boolean;
begin
  Result := true;
end;

function TSimulatedUsb.Start: boolean;
begin
  Result := true;
end;

function TSimulatedUsb.Stop: boolean;
begin
  Result := true;
end;

procedure Check(Condition: boolean; const MessageText: string);
begin
  if not Condition then raise Exception.Create(MessageText);
end;

procedure CheckTeamRotation;
var
  Team, Singer: integer;
  Rounds: ARounds;
begin
  Party.Clear;
  for Team := 0 to 1 do
  begin
    Party.AddTeam('Team ' + IntToStr(Team));
    for Singer := 0 to 3 do Party.AddPlayer(Team, IntToStr(Singer));
  end;
  SetLength(Rounds, 1);
  Check(Party.StartGame(Rounds), 'Start the rotation fixture');
  Party.Rounds[Party.CurrentRound].VoiceCount := 3;
  for Team := 0 to High(Party.Teams) do
  begin
    Party.Teams[Team].NextPlayer := 3;
    Party.RefreshRoundRoster;
    Check((Party.TeamSingerIndex(Team, 0) = 3) and (Party.TeamSingerIndex(Team, 1) = 0) and
      (Party.TeamSingerIndex(Team, 2) = 1), 'Three-singer groups wrap around each roster');
  end;
  Check(Party.RoundBlockReason = 'PARTY_TEAM_INPUTS_UNAVAILABLE',
    'A valid six-singer roster without six separate microphone inputs must fail');
  Party.IncTimesPlayed;
  for Team := 0 to High(Party.Teams) do
    for Singer := 0 to 3 do
      Check(Party.Teams[Team].Players[Singer].TimesPlayed = Ord(Singer <> 2),
        'All three active singers, and only those singers, receive their turn');
  Party.Rounds[Party.CurrentRound].VoiceCount := 5;
  Check(Party.RoundBlockReason = 'PARTY_TEAM_VOICE_ROSTER_UNAVAILABLE',
    'A group must not reuse a singer for more than one voice');
  Party.Rounds[Party.CurrentRound].VoiceCount := 13;
  Check(Party.RoundBlockReason = 'PARTY_TEAM_VOICE_CAPACITY_UNAVAILABLE',
    'Too many simultaneous inputs must fail preflight before allocating slots');
  WriteLn('PASS: three-voice rotation, distinct roster members, and input capacity.');
end;

function ToneSample(Frequency: real; Sample: integer): smallint;
begin
  Result := Round(8192 * Sin(2 * Pi * Frequency * Sample / 48000));
end;

function PhonePacket(Sequence: integer; Frequency: real): string;
var
  Bytes: RawByteString;
  I: integer;
  Sample: smallint;

  procedure Put32(Offset: integer; Value: cardinal);
  var
    J: integer;
  begin
    for J := 0 to 3 do Bytes[Offset + J + 1] := AnsiChar((Value shr (J * 8)) and 255);
  end;

begin
  SetLength(Bytes, 980);
  FillChar(Bytes[1], Length(Bytes), 0);
  Bytes[1] := 'U';
  Bytes[2] := 'A';
  Bytes[3] := 'P';
  Bytes[4] := '1';
  Put32(4, Sequence);
  Put32(8, 48000);
  Put32(12, 480);
  Put32(16, (Sequence - 1) * 480);
  for I := 0 to 479 do
  begin
    Sample := ToneSample(Frequency, (Sequence - 1) * 480 + I);
    Move(Sample, Bytes[21 + I * 2], SizeOf(Sample));
  end;
  Result := EncodeStringBase64(Bytes);
end;

procedure SendPhone(Slot, Sequence: integer; const Player: string; Frequency: real;
  CaptureEndUs: int64 = 0);
begin
  PhoneAudio.Signal(UTF8String(Format('{"type":"audio.pcm","slot":%d,"playerId":"%s","pcm":"%s","captureEpoch":1,"captureEndHostUs":%d}',
    [Slot, Player, PhonePacket(Sequence, Frequency), CaptureEndUs])));
  UpdatePhoneAudio;
end;

var
  Device: TSimulatedUsb;
  Capture: TSimulatedCapture;
  Usb, Phone: TCaptureBuffer;
  Samples: array[0..8191] of smallint;
  I, UsbPitch, PhonePitch, TracePitch, T, J, Expected: integer;
  Key: string;
  StartUs: int64;
  Bound: boolean;
  Rounds: ARounds;
  CueTargets: TPartyAudienceTargets;
begin
  Ini := TIni.Create;
  Device := TSimulatedUsb.Create;
  Capture := TSimulatedCapture.Create;
  Bound := ParamStr(2) = 'party';
  try
    Usb := AudioInputProcessor.Sound[0];
    Phone := AudioInputProcessor.Sound[1];
    Usb.MonitorOnly := true;
    Phone.MonitorOnly := true;
    Device.AudioFormat := TAudioFormatInfo.Create(2, 48000, asfS16);
    SetLength(Device.CaptureChannel, 2);
    Device.LinkCaptureBuffer(0, Usb);
    SetLength(Ini.InputDeviceConfig, 1);
    Device.CfgIndex := 0;
    SetLength(AudioInputProcessor.DeviceList, 1);
    AudioInputProcessor.DeviceList[0] := Device;
    Device.CaptureEndpoint := 'usb-A';
    Ini.MicDelay := 140;
    Check(AudioInputProcessor.MissingMicDelays(0) = 0, 'Lyrics only never needs a mic');
    Check(AudioInputProcessor.MissingMicDelays(2) = 1, 'Only the physical mic needs calibration');
    Ini.RememberMicDelay(AudioInputProcessor.PhysicalMicKey(0), 35);
    Check((AudioInputProcessor.MissingMicDelays(2) = 0) and
      (ConfiguredPlayerDelayMs(0) + Ini.MicDelay = 35), 'Use measured delay instead of adding 140 ms');
    Ini.SlotDelay[0] := 50;
    Check(ConfiguredPlayerDelayMs(0) + Ini.MicDelay = 85, 'Keep positive slot trim after calibration');
    Ini.SlotDelay[0] := -20;
    Check(ConfiguredPlayerDelayMs(0) + Ini.MicDelay = 15, 'Keep negative slot trim after calibration');
    Ini.SlotDelay[0] := 0;
    Device.CaptureEndpoint := 'usb-B';
    Check(AudioInputProcessor.MissingMicDelays(1) = 1, 'New device on same slot must calibrate');
    Device.CaptureEndpoint := 'usb-A';
    Device.LinkCaptureBuffer(1, Phone);
    Check(AudioInputProcessor.MissingMicDelays(2) = 2, 'Channels calibrate separately');
    Device.LinkCaptureBuffer(1, nil);
    Device.LinkCaptureBuffer(0, Phone);
    Check((AudioInputProcessor.MissingMicDelays(2) = 0) and (Phone.PhysicalDelayMs = 35),
      'Calibration must follow the channel when players switch');
    Device.LinkCaptureBuffer(0, Usb);
    SetLength(AudioInputProcessor.DeviceList, 0);
    Check(PhoneAudio.Start('ipc://', '', ParamStr(1)), PhoneAudio.LastError);
    try
      RemoteInputProcessor.AssignPlayerSlot(1, 'first', 'singer', 2, 0, '0123456789abcdef0123456789abcdef');
      Key := PhoneDelayKey(1, 'first');
      Check((Key <> '') and (PhoneDelayKey(1, 'other') = ''), 'Only the current browser owns its estimate');
      Phone.PhonePriorKey := Key;
      Phone.PhoneTiming.Start('first', 140, 160);
      Phone.PhoneTiming.Epoch := 1;
      for I := 0 to 4 do
        for J := 0 to 6 do
        begin
          T := 500 + I * 1800 + J * 180;
          Phone.PhoneTiming.AddNote(T, T+180, (J*5 + I*3) mod 12, I);
        end;
      for T := 0 to 250 do
      begin
        J := T * 40 - 600;
        if (J < 0) or (J mod 1800 >= 1260) then Expected := -1
        else Expected := ((J mod 1800 div 180) * 5 + (J div 1800) * 3) mod 12;
        Phone.PhoneTiming.Observe(T * 40, Expected);
      end;
      AudioInputProcessor.RememberPhoneDelays;
      RemoteInputProcessor.AssignPlayerSlot(1, 'second', 'singer', 2, 0, '0123456789abcdef0123456789abcdef');
      Check((Key = PhoneDelayKey(1, 'second')) and (Abs(Ini.KnownMicDelay(Key)-240) <= 30),
        'Remember a stable fit across rooms for the same browser');
      Phone.Clear;
      RemoteInputProcessor.AssignPlayerSlot(1, 'phone', 'singer', 2, 0);
      Check(PhoneDelayKey(1, 'phone') = '', 'Never persist an ephemeral player ID');
      PhoneAudio.Signal('{"type":"remote.players.snapshot","players":[{"playerId":"phone","slot":2}]}');
      if Bound then
      begin
        Party := TPartyGame.Create;
        Party.AddTeam('Local');
        Party.AddTeam('Phone');
        Party.AddPlayer(0, 'Same name', 'controller', false);
        Party.AddPlayer(0, 'Same name', 'waiting-phone', true);
        Party.AddPlayer(1, 'Same name', 'phone');
        Party.AddPlayer(1, 'Same name', 'waiting-controller', false);
        Party.AddPlayer(1, 'Same name');
        SetLength(Party.Modes, 1);
        Party.DefaultModeInfo(Party.Modes[0]);
        Party.Modes[0].CanParty := true;
        SetLength(Rounds, 1);
        Check(Party.StartGame(Rounds), 'Start the real Party roster');
        Party.Teams[0].NextPlayer := 0;
        Party.Teams[1].NextPlayer := 0;
        Party.RefreshRoundRoster;
        CueTargets := Party.AudienceCueTargets;
        Check((Length(CueTargets) = 2) and
          (CueTargets[0] = 'waiting-phone') and (CueTargets[1] = 'waiting-controller'),
          'Only inactive enrolled participants may receive choir cues');
        CueTargets := Party.AudienceCueTargets(1);
        Check((Length(CueTargets) = 1) and (CueTargets[0] = 'waiting-phone'),
          'The first team receives only its assigned choir cue');
        CueTargets := Party.AudienceCueTargets(2);
        Check((Length(CueTargets) = 1) and (CueTargets[0] = 'waiting-controller'),
          'The second team receives only its assigned choir cue');
        Check((Party.Teams[0].Players[0].ParticipantId = 'controller') and
          (Party.TeamSingerParticipantId(0) = 'controller') and
          (Party.TeamSingerPhoneId(0) = '') and Party.LocalTeamSingerSlot(0),
          'A controller-only claim must retain its participant ID and select USB');
        RemoteInputProcessor.AssignPlayerSlot(0, 'controller', 'controller', 1, 0);
        PhoneAudio.Signal('{"type":"remote.players.snapshot","players":[{"playerId":"controller","slot":1},{"playerId":"phone","slot":2}]}');
        SetLength(AudioInputProcessor.DeviceList, 1);
        AudioInputProcessor.DeviceList[0] := Device;
        SetLength(Ini.InputDeviceConfig[0].ChannelToPlayerMap, 2);
        Ini.InputDeviceConfig[0].ChannelToPlayerMap[0] := 1;
        Ini.InputDeviceConfig[0].ChannelToPlayerMap[1] := 1;
        Check(not Party.TeamInputsReady, 'Duplicate physical channels for one singer must fail preflight');
        Ini.InputDeviceConfig[0].ChannelToPlayerMap[1] := 2;
        Check(Party.TeamInputsReady, 'A bound phone and one USB singer should pass preflight');
        Capture.CaptureStart(2);
      end;
        for I := 0 to High(Samples) div 2 do
        begin
          Samples[I * 2] := ToneSample(550, I);
          Samples[I * 2 + 1] := 0;
        end;
        AudioInputProcessor.HandleMicrophoneData(PByteArray(@Samples[0]), SizeOf(Samples), Device);
        Usb.AnalyzeBuffer;
        Check(Usb.ToneValid and (Usb.ToneAbs = 37), '550 Hz must not score as 110 Hz');
      for I := 0 to High(Samples) div 2 do
      begin
        Samples[I * 2] := ToneSample(440, I);
        Samples[I * 2 + 1] := ToneSample(659.2551138, I);
      end;
      AudioInputProcessor.HandleMicrophoneData(PByteArray(@Samples[0]), SizeOf(Samples), Device);
      StartUs := int64(GetTickCount64) * 1000 - 130000;
      for I := 1 to 12 do SendPhone(2, I, 'phone', 523.2511306, StartUs + I * 10000);
      Usb.AnalyzeBuffer;
      Phone.AnalyzeBuffer;
      Check(Usb.HasLocalCapture and not Phone.HasLocalCapture, 'USB and phone should use distinct capture inputs');
      Check(Usb.ToneValid and Phone.ToneValid, 'Both pitches should be valid');
      UsbPitch := Usb.ToneAbs mod 12;
      PhonePitch := Phone.ToneAbs mod 12;
      Check((UsbPitch = 33 mod 12) and (PhonePitch = 36 mod 12), '440 Hz and 523 Hz must land in their own slots');
      if Bound then
      begin
        Check(Phone.AnalyzePhoneWindow(1, StartUs + 79000, 2048) and
          Phone.ToneValid and (Phone.ToneAbs mod 12 = PhonePitch),
          'The checked timestamped scoring window must get the bound phone pitch');
        // History ends at 120 ms. The full window needs 133 ms, the short
        // one only 111 ms. At 125 ms the full window is still in flight.
        Check(not Phone.AnalyzePhoneWindow(1, StartUs + 90000, 4096, false, -1, StartUs + 125000),
          'Early polling must not shorten a window while the last samples are pending');
        Check(not Phone.AnalyzePhoneWindow(1, StartUs + 81000, 4096, false, -1, StartUs + 125000),
          'Early polling must not snap the end to the previous packet');
        Check(Phone.AnalyzePhoneWindow(1, StartUs + 90000, 4096, false, -1, StartUs + 170000),
          'A missing packet must still allow short-window recovery');
        Check(Phone.AnalyzePhoneWindow(1, StartUs + 90000, 4096),
          'Deadline reads must recover immediately');
        Check(Phone.AnalyzePhoneWindow(1, StartUs + 75000, 4096, false, -1, StartUs + 125000),
          'A complete window must be scored without an extra wait');
        Phone.PhoneTiming.Start('phone', 140, 160);
        Phone.PhoneTiming.Epoch := 1;
        Check(Phone.ReadPhoneTrace(1, 4, StartUs + 75000, 4096, false, TracePitch) and
          (TracePitch = PhonePitch) and (Phone.PhoneTiming.Phrases = 0),
          'A live read must agree with the scoring window without contributing calibration');
        Phone.PhoneTiming.Epoch := 2;
        Check(not Phone.ReadPhoneTrace(1, 4, StartUs + 75000, 4096, false, TracePitch),
          'The trace must not show samples from another capture epoch');
        Phone.PhoneTiming.Epoch := 1;
        Check(not Phone.AnalyzePhoneWindow(1, StartUs + 81000, 4096, false, 4, StartUs + 800000),
          'A snapped end must wait for the exact scoring window');
        Check(not Phone.AnalyzePhoneWindow(1, StartUs + 81000, 4096, false, 4, StartUs + 850000),
          'A snapped end must not replace a prepared window after the live grace period');
        Check(Phone.AnalyzePhoneWindow(1, StartUs + 81000, 4096, false, 4),
          'The scoring deadline must still allow a snapped end');
        Check(not Phone.AnalyzePhoneWindow(1, StartUs + 90000, 4096, false, 5, StartUs + 900000),
          'A late partial capture must get its own recovery grace');
        Check(Phone.AnalyzePhoneWindow(1, StartUs + 90000, 4096, false, 5, StartUs + 930000),
          'Recovery grace must expire without blocking later frames');
        Check(not Phone.AnalyzePhoneWindow(1, StartUs + 90000, 4096, false, 6, StartUs + 940000),
          'The next partial beat must not inherit the previous timer');
        Check(Phone.AnalyzePhoneWindow(1, StartUs + 90000, 4096, false, 6),
          'At the scoring deadline even a late partial read must resolve');
        Phone.PhoneTiming.Start('', 0, 0);
      end;

      for I := 13 to 24 do SendPhone(2, I, 'impostor', 659.2551138);
      for I := 25 to 36 do SendPhone(1, I, 'phone', 659.2551138);
      if Bound then
        for I := 37 to 48 do SendPhone(1, I, 'controller', 659.2551138);
      Usb.AnalyzeBuffer;
      Phone.AnalyzeBuffer;
      Check(Usb.ToneValid and (Usb.ToneAbs mod 12 = UsbPitch), 'Phone packets cannot impersonate the USB singer');
      Check(Phone.ToneValid and (Phone.ToneAbs mod 12 = PhonePitch), 'Unassigned packets cannot impersonate the phone singer');

      RemoteInputProcessor.ClearPlayerSlot(1);
      PhoneAudio.Signal('{"type":"remote.players.snapshot","players":[]}');
      if not Bound then Sleep(300);
      UpdatePhoneAudio;
      if Bound then
      begin
        Check(not Phone.AnalyzePhoneWindow(1, StartUs + 79000, 2048),
          'Disconnect must invalidate the old timestamped history immediately');
        RemoteInputProcessor.AssignPlayerSlot(1, 'replacement', 'singer', 2, 0);
        PhoneAudio.Signal('{"type":"remote.players.snapshot","players":[{"playerId":"replacement","slot":2}]}');
        for I := 1 to 12 do SendPhone(2, I, 'replacement', 659.2551138);
        Phone.AnalyzeBuffer;
        Check(not Phone.ToneValid and (Party.RoundBlockReason = 'PARTY_ROSTER_PHONE_EXPECTED'),
          'A replacement slot owner cannot impersonate the bound singer');
        RemoteInputProcessor.ClearPlayerSlot(1);
        PhoneAudio.Signal('{"type":"remote.players.snapshot","players":[]}');
      end;
      for I := 37 to 48 do SendPhone(2, I, 'phone', 659.2551138);
      for I := 49 to 60 do SendPhone(2, I, 'impostor', 659.2551138);
      AudioInputProcessor.HandleMicrophoneData(PByteArray(@Samples[0]), SizeOf(Samples), Device);
      Usb.AnalyzeBuffer;
      Phone.AnalyzeBuffer;
      Check(not RemoteInputProcessor.HasAssignedPlayer(1), 'Disconnected phone assignment should clear');
      Check(not Phone.ToneValid, 'Disconnected and impersonating packets must not acquire the phone slot');
      Check(Usb.ToneValid and (Usb.ToneAbs mod 12 = UsbPitch), 'Continuing USB input must stay with the USB singer');
      if Bound then
      begin
        RemoteInputProcessor.AssignPlayerSlot(1, 'phone', 'singer', 2, 0);
        PhoneAudio.Signal('{"type":"remote.players.snapshot","players":[{"playerId":"phone","slot":2}]}');
        for I := 1 to 12 do SendPhone(2, I, 'phone', 523.2511306);
        Phone.AnalyzeBuffer;
        Check(Party.TeamInputsReady and Phone.ToneValid and (Phone.ToneAbs mod 12 = PhonePitch),
          'The same phone ID can reconnect and resume its original scoring slot');
        WriteLn('PASS: roster-bound timestamped capture, replacement rejection, and same-ID reconnect.');
        Party.Teams[0].NextPlayer := 1;
        Party.RefreshRoundRoster;
        CueTargets := Party.AudienceCueTargets;
        Check((Length(CueTargets) = 2) and
          (CueTargets[0] = 'controller') and (CueTargets[1] = 'waiting-controller'),
          'A phone selected as the next lead must leave the cue audience');
        Party.Rounds[Party.CurrentRound].VoiceCount := 2;
        Check(Length(Party.AudienceCueTargets) = 0,
          'Both active duet singers are excluded, as are unregistered inactive seats');
        WriteLn('PASS: choir cue recipients follow the live solo and duet roster.');
        CheckTeamRotation;
      end;
      WriteLn('PASS: simulated USB pitch ', UsbPitch, ' and phone pitch ', PhonePitch,
        ' routed separately. Disconnect and impersonation did not credit the phone slot.');
    finally
      PhoneAudio.Stop;
    end;
  finally
    Capture.CaptureStop;
    Capture.Free;
    SetLength(AudioInputProcessor.DeviceList, 0);
    FreeAndNil(Party);
    Device.LinkCaptureBuffer(0, nil);
    Device.Free;
    Ini.Free;
  end;
end.
