program mixed_input_pitch_test;

{$MODE Delphi}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Math, Base64, UIni, UMusic, URecord, UPhoneAudio, URemoteInput;

type
  TSimulatedUsb = class(TAudioInputDevice)
    function Start: boolean; override;
    function Stop: boolean; override;
    function GetVolume: single; override;
    procedure SetVolume(Volume: single); override;
  end;

function TSimulatedUsb.Start: boolean;
begin
  Result := true;
end;

function TSimulatedUsb.Stop: boolean;
begin
  Result := true;
end;

function TSimulatedUsb.GetVolume: single;
begin
  Result := 1;
end;

procedure TSimulatedUsb.SetVolume(Volume: single);
begin
end;

procedure Check(Condition: boolean; const MessageText: string);
begin
  if not Condition then raise Exception.Create(MessageText);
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
  for I := 0 to 479 do
  begin
    Sample := ToneSample(Frequency, (Sequence - 1) * 480 + I);
    Move(Sample, Bytes[21 + I * 2], SizeOf(Sample));
  end;
  Result := EncodeStringBase64(Bytes);
end;

procedure SendPhone(Slot, Sequence: integer; const Player: string; Frequency: real);
begin
  PhoneAudio.Signal(UTF8String(Format('{"type":"audio.pcm","slot":%d,"playerId":"%s","pcm":"%s"}',
    [Slot, Player, PhonePacket(Sequence, Frequency)])));
  UpdatePhoneAudio;
end;

var
  Device: TSimulatedUsb;
  Usb, Phone: TCaptureBuffer;
  Samples: array[0..4095] of smallint;
  I, UsbPitch, PhonePitch: integer;
begin
  Ini := TIni.Create;
  Device := TSimulatedUsb.Create;
  try
    Usb := AudioInputProcessor.Sound[0];
    Phone := AudioInputProcessor.Sound[1];
    Usb.MonitorOnly := true;
    Phone.MonitorOnly := true;
    Device.AudioFormat := TAudioFormatInfo.Create(1, 48000, asfS16);
    SetLength(Device.CaptureChannel, 1);
    Device.LinkCaptureBuffer(0, Usb);
    Check(PhoneAudio.Start('ipc://', '', ParamStr(1)), PhoneAudio.LastError);
    try
      RemoteInputProcessor.AssignPlayerSlot(1, 'phone', 'singer', 2, 0);
      PhoneAudio.Signal('{"type":"remote.players.snapshot","players":[{"playerId":"phone","slot":2}]}');
      for I := 0 to High(Samples) do Samples[I] := ToneSample(440, I);
      AudioInputProcessor.HandleMicrophoneData(PByteArray(@Samples[0]), SizeOf(Samples), Device);
      for I := 1 to 12 do SendPhone(2, I, 'phone', 523.2511306);
      Usb.AnalyzeBuffer;
      Phone.AnalyzeBuffer;
      Check(Usb.HasLocalCapture and not Phone.HasLocalCapture, 'USB and phone should use distinct capture inputs');
      Check(Usb.ToneValid and Phone.ToneValid, 'Both pitches should be valid');
      UsbPitch := Usb.ToneAbs mod 12;
      PhonePitch := Phone.ToneAbs mod 12;
      Check((UsbPitch = 33 mod 12) and (PhonePitch = 36 mod 12), '440 Hz and 523 Hz must land in their own slots');

      for I := 13 to 24 do SendPhone(2, I, 'impostor', 659.2551138);
      for I := 25 to 36 do SendPhone(1, I, 'phone', 659.2551138);
      Usb.AnalyzeBuffer;
      Phone.AnalyzeBuffer;
      Check(Usb.ToneValid and (Usb.ToneAbs mod 12 = UsbPitch), 'Phone packets cannot impersonate the USB singer');
      Check(Phone.ToneValid and (Phone.ToneAbs mod 12 = PhonePitch), 'Unassigned packets cannot impersonate the phone singer');

      RemoteInputProcessor.ClearPlayerSlot(1);
      PhoneAudio.Signal('{"type":"remote.players.snapshot","players":[]}');
      Sleep(300);
      UpdatePhoneAudio;
      for I := 37 to 48 do SendPhone(2, I, 'phone', 659.2551138);
      for I := 49 to 60 do SendPhone(2, I, 'impostor', 659.2551138);
      AudioInputProcessor.HandleMicrophoneData(PByteArray(@Samples[0]), SizeOf(Samples), Device);
      Usb.AnalyzeBuffer;
      Phone.AnalyzeBuffer;
      Check(not RemoteInputProcessor.HasAssignedPlayer(1), 'Disconnected phone assignment should clear');
      Check(not Phone.ToneValid, 'Disconnected and impersonating packets must not acquire the phone slot');
      Check(Usb.ToneValid and (Usb.ToneAbs mod 12 = UsbPitch), 'Continuing USB input must stay with the USB singer');
      WriteLn('PASS: simulated USB pitch ', UsbPitch, ' and phone pitch ', PhonePitch,
        ' routed separately. Disconnect and impersonation did not credit the phone slot.');
    finally
      PhoneAudio.Stop;
    end;
  finally
    Device.LinkCaptureBuffer(0, nil);
    Device.Free;
    Ini.Free;
  end;
end.
