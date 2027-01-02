program test_vocal_worker;
{$mode delphi}
uses {$IFDEF UNIX}cthreads,{$ENDIF} SysUtils, UVocalWorker;
var W: TVocalWorker; PCM, Answer: TVocalSamples; I: integer;
begin
  W := TVocalWorker.Create;
  try
    SetLength(PCM, 44100 * 8);
    for I := 0 to High(PCM) do PCM[I] := (I mod 97) / 97;
    Answer := W.Request(0, 44100, PCM);
    if Length(Answer) <> Length(PCM) then Halt(1);
    for I := 0 to High(PCM) do if Answer[I] <> PCM[I] then Halt(2);
    WriteLn('Vocal worker IPC OK');
    Answer := W.Request(1, 44100, PCM);
    if Length(Answer) <> Length(PCM) then Halt(3);
    if CompareMem(@Answer[0], @PCM[0], Length(PCM) * SizeOf(Single)) then Halt(4);
    WriteLn('VocalSplit inference OK');
  finally
    W.Free;
  end;
end.
