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
    SetLength(PCM, 48000*2);
    for I := 0 to High(PCM) do PCM[I] := 0.1 * Sin(2*Pi*440*(I div 2)/48000);
    Answer := W.Request(3, 48000, PCM);
    if (Round(Answer[0]) <> 101) or (Abs(Answer[52]-33) > 0.1) then Halt(5);
    Answer := W.Request(3, 48000, PCM, '0'#9'1'#9'test '#9'case');
    if Round(Answer[1]) <> 6 then Halt(7);
    WriteLn('WordSync inference OK');
    Answer := W.Request(5, 48000, PCM);
    if (Length(Answer) <> 101) or (Abs(Answer[50]-33) > 0.1) then Halt(8);
    FillChar(PCM[0], Length(PCM)*SizeOf(Single), 0);
    Answer := W.Request(3, 48000, PCM);
    if Answer[52] <> -100 then Halt(6);
    WriteLn('Editor contour OK');
    Answer := W.Request(6, 48000, PCM, '100000'#9'100:test');
    if (Length(Answer) <> 1) or (Answer[0] <> 0) then Halt(9);
    WriteLn('Silent rap input rejected');
  finally
    W.Free;
  end;
end.
