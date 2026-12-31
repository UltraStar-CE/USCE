program test_replay_pcm;

{$mode delphi}
{$ASSERTIONS ON}

// fpc -Cr -Co -Fusrc/base tools/test_replay_pcm.pas
uses UReplayPCM;

var
  A: array[0..440] of SmallInt;
  B: array[0..479] of SmallInt;
  I: integer;
  Take: TVoiceMix;
begin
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
  WriteLn('Replay PCM tests passed');
end.
