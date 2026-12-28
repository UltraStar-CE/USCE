{ Reference for phone_pitch_parity.mjs. Read mono S16 windows from stdin. }
program phone_pitch_parity;
{$mode Delphi}{$H+}
uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes, SysUtils, UIni, URecord, UPhoneAudio, URemoteInput;

procedure CheckPitchFrames;
var
  Player: TRemotePlayerBuffer;
  Frame: TRemotePitchFrame;
  Tone: TRemoteToneSample;
  I: integer;
begin
  Player := TRemotePlayerBuffer.Create;
  try
    Player.AssignPlayer('phone', 'singer', 1, 0);
    Frame := Default(TRemotePitchFrame);
    Frame.CamdfV1 := true;
    Frame.SongSeq := 1;
    Frame.DurUs := 10000;
    Frame.Voiced := true;
    Frame.ShortCents := 7200;
    for I := 0 to 4 do
    begin
      Frame.SongTimeUs := I * 10000;
      Frame.F0Cents := 5500;
      if I = 2 then Frame.F0Cents := 6900;
      if I = 3 then Frame.F0Cents := 0;
      Player.AddFrame(Frame);
    end;
    if not Player.TryConsumeToneForBeat(1, 1, 0, 0, Tone, 20000, false) or
       (Tone.ToneAbs <> 33) or (Tone.Tone <> 9) then
      raise Exception.Create('CAMDF centre replaced by adjacent tones');
    if Player.TryConsumeToneForBeat(1, 1, 0, 0, Tone, 20000, false) then
      raise Exception.Create('Duplicate beat');
    if Player.TryConsumeToneForBeat(1, 2, 0, 0, Tone, 30000, false) or Tone.ToneValid then
      raise Exception.Create('Silent centre replaced by a voiced neighbour');
    if not Player.TryConsumeToneForBeat(1, 3, 0, 0, Tone, 30000, true) or
       (Tone.ToneAbs <> 36) or (Tone.Tone <> 0) then
      raise Exception.Create('Short window ignored');
    if Player.TryConsumeToneForBeat(1, 4, 0, 0, Tone, 120000, false) then
      raise Exception.Create('Stale frame reused');
  finally Player.Free; end;
end;

var
  InputPCM: THandleStream;
  Capture: TCaptureBuffer;
  Header: packed record
    Count: Word;
    Gate, ThresholdIndex, MeasureBoost: Byte;
  end;
  Samples: array[0..CaptureWindowSamples-1] of SmallInt;
  Gates: array[0..CaptureWindowSamples-1] of Byte;
  Remaining: LongWord;
begin
  CheckPitchFrames;
  InputPCM := THandleStream.Create(StdInputHandle);
  Ini := TIni.Create;
  Capture := TCaptureBuffer.Create;
  try
    if Capture.PitchAlgorithm <> PDA_CAMDF then
      raise Exception.Create('Run the benchmark with the default CAMDF detector');
    InputPCM.ReadBuffer(Remaining, SizeOf(Remaining));
    while Remaining > 0 do
    begin
      Dec(Remaining);
      InputPCM.ReadBuffer(Header, SizeOf(Header));
      if ((Header.Count <> 2048) and (Header.Count <> 4096)) or
         (Header.Gate > PhoneGateRecoverable) or
         (Header.ThresholdIndex > High(IThresholdVals)) or (Header.MeasureBoost > 1) then
        raise Exception.Create('Invalid pitch fixture header');
      InputPCM.ReadBuffer(Samples, Header.Count * SizeOf(SmallInt));
      Ini.ThresholdIndex := Header.ThresholdIndex;
      FillChar(Gates, Header.Count, Header.Gate);
      { MaxSampleVolume covers 4096 samples even in short-window mode. }
      Capture.Clear;
      Capture.AnalysisBufferSize := Header.Count;
      Capture.SubmitPhonePcm(@Samples[0], Header.Count, @Gates[0]);
      Capture.AnalyzeBuffer(Header.MeasureBoost <> 0);
      WriteLn(Capture.ToneAbs, ' ', Ord(Capture.ToneValid), ' ',
        Capture.PhoneRecoverableTone, ' ', Ord(Capture.PhoneAboveHalfMeter), ' ',
        Round(Capture.MaxSampleVolume * 32768), ' ', Capture.LastAnalysisMicroseconds:0:3);
    end;
  finally
    Capture.Free;
    Ini.Free;
    InputPCM.Free;
  end;
end.
