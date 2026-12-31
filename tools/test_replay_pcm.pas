program test_replay_pcm;

{$mode delphi}
{$ASSERTIONS ON}

// fpc -Cr -Co -Fusrc/base tools/test_replay_pcm.pas
uses UReplayPCM;

const
  Rates: array[0..3] of integer = (24000, 44100, 48000, 96000);
  Sizes: array[0..5] of integer = (1, 147, 148, 8 * VoiceRate, 240 * VoiceRate, MaxReplaySeconds * VoiceRate);
var
  A: array[0..440] of SmallInt;
  B: array[0..479] of SmallInt;
  I: integer;
  Take: TVoiceMix;
  Rate, Frames, Samples: integer;
begin
  for Rate in Rates do
    for Samples in Sizes do
    begin
      Frames := ReplayFrameCount(Samples, Rate);
      Assert(Int64(Frames - 1) * VoiceRate div Rate < Samples);
      Assert(Int64(Frames) * VoiceRate div Rate >= Samples);
    end;

  for I := 0 to High(A) do A[I] := 18000;
  for I := 0 to High(B) do B[I] := 19000;
  BeginTake(1);
  IncludeMic(@A, 0);
  IncludeMic(@B, 10);
  SetTakeClock(1000000, 0, true);
  RecordMic(@A, @A[0], Length(A), 44100, 1010000);
  RecordMic(@B, @B[0], Length(B), 48000, 1020000);
  RecordMic(@I, @A[0], Length(A), 44100, 1020000);
  SetTakeClock(1020000, 0.02, false);
  RecordMic(@A, @A[0], Length(A), 44100, 1030000);
  SetTakeClock(2000000, 0.02, true);
  RecordMic(@A, @A[0], Length(A), 44100, 2010000);
  Take := EndTake;
  Assert(Length(Take) = VoiceRate);
  for I := 0 to 440 do
  begin
    Assert(Take[I] = 37000);
    Assert(Take[I + 441] = 0);
    Assert(Take[I + 882] = 18000);
  end;
  Assert(EndTake = nil);
  BeginTake(MaxReplaySeconds + 1);
  IncludeMic(@A, 0);
  SetTakeClock(1000000, 0, true);
  RecordMic(@A, @A[0], Length(A), 44100, 1010000);
  Assert(EndTake = nil);
  BeginTake(1);
  IncludeMic(@A, 0);
  SetTakeClock(1000000, 0, true);
  RecordMic(@A, @A[0], Length(A), 44100, 1010000);
  DiscardTake;
  Assert(EndTake = nil);
  // A paused restart discards earlier samples and begins again at resume.
  BeginTake(1);
  IncludeMic(@A, 0);
  SetTakeClock(1000000, 0, true);
  RecordMic(@A, @A[0], Length(A), 44100, 1010000);
  DiscardTake;
  BeginTake(1);
  IncludeMic(@B, 0);
  SetTakeClock(2000000, 0, false);
  RecordMic(@B, @B[0], Length(B), 48000, 2010000);
  SetTakeClock(3000000, 0, true);
  RecordMic(@B, @B[0], Length(B), 48000, 3010000);
  Take := EndTake;
  Assert(Take[0] = 19000);
  Assert(Take[441] = 0);
  WriteLn('Replay PCM tests passed');
end.
