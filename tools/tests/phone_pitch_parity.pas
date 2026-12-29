{ Reference for phone_pitch_parity.mjs. Read mono S16 windows from stdin. }
program phone_pitch_parity;
{$mode Delphi}{$H+}
uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes, SysUtils, UIni, URecord, UPhoneAudio;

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
