program loudness_test;

{$mode Delphi}

uses {$IFDEF UNIX}cthreads, cwstring,{$ENDIF} Math, SysUtils, SDL2,
  UIni, UMusic, UPath, UPathUtils, UPlatform, UAudioDecoder_FFmpeg,
  UAudioPlayback_SDL, ULoudness;

procedure Check(Condition: boolean; const Message: string);
begin
  if not Condition then raise Exception.Create(Message);
end;

procedure TestMeter;
var
  Meter: TLoudnessMeter;
  M: TLoudness;
  Gain: ITrackGain;
  I: integer;
  Sample, First: double;
begin
  Meter := TLoudnessMeter.Create(48000, 2);
  try
    for I := 0 to 47999 do
    begin
      Meter.AddSample(0, 0);
      Meter.AddSample(1, 0);
    end;
    Check(not Meter.Measure(M), 'silence');
  finally
    Meter.Free;
  end;
  Meter := TLoudnessMeter.Create(48000, 2);
  try
    for I := 0 to 95999 do
    begin
      Sample := 0.1 * Sin(2 * Pi * 1000 * I / 48000);
      Meter.AddSample(0, Sample);
      Meter.AddSample(1, Sample);
      if I = 10000 then Check(not Meter.Measure(M), 'incomplete window');
    end;
    Check(Meter.Measure(M) and (Abs(M.LUFS + 20) < 0.05), 'stereo reference');
    Check(Abs(M.Peak - 0.1) < 0.00001, 'sample peak');
    Check(Abs(M.LUFS + 20 * Log10(M.Gain) + 18) < 0.001, 'target');
    M.LUFS := -50;
    Check(Abs(20 * Log10(M.Gain) - 6) < 0.001, 'boost limit');
    M.Peak := 1;
    Check(Abs(20 * Log10(M.Gain) + 1) < 0.001, 'peak limit');
    M.LUFS := 0;
    Check(Abs(20 * Log10(M.Gain) + 12) < 0.001, 'cut limit');
  finally
    Meter.Free;
  end;
  Gain := TTrackGain.Create;
  Check(Gain.ForBuffer(1, 0.1) = 1, 'start immediately');
  Gain.Publish(0.5);
  First := Gain.ForBuffer(2, 0.1);
  Check(Abs(20 * Log10(First) + 0.3) < 0.001, 'gain ramp');
  Check(Gain.ForBuffer(2, 0.1) = First, 'same buffer for both K tracks');
  for I := 3 to 30 do First := Gain.ForBuffer(I, 0.1);
  Check(Abs(First - 0.5) < 0.00001, 'settled gain');
end;

var
  Player: IAudioPlayback;
  Backing: IPath;
begin
  TestMeter;
  if ParamCount < 3 then Halt(0);
  Check(SDL_Init(0) = 0, 'SDL init');
  Platform.Init;
  SoundPath := Path(ParamStr(3));
  Check(Platform.GetGameUserPath.GetAbsolutePath.RemovePathDelim.Equals(
    Path(ExtractFilePath(ParamStr(0))).GetAbsolutePath.RemovePathDelim), 'test requires isolated portable profile');
  Ini := TIni(TIni.NewInstance);
  Ini.AudioVolume := 100;
  Ini.VocalsVolume := 100;
  Ini.ReplayGain := StrToInt(ParamStr(2));
  InitializeSound;
  Player := AudioPlayback;
  try
    Check(Assigned(Player) and (Player.GetName = 'SDL_Playback'), 'SDL playback');
    if ParamCount >= 4 then
    begin
      Backing := Path(ParamStr(4));
      // Skip a preview before its measurement starts. It must not be cached
      // or able to change the next playback.
      Check(Player.Open(Backing, nil), 'preview opens');
      SDL_Delay(25);
    end;
    Check(Player.Open(Path(ParamStr(1)), Backing), 'audio opens');
    Player.Play;
    SDL_Delay(3000);
    if Assigned(Backing) then
    begin
      Check(Player.HasInstrumentalTrack, 'backing track');
      Player.SetVocalsBalance(0.5);
      SDL_Delay(650);
      Player.SetVocalsBalance(0);
      SDL_Delay(650);
      Player.SetVocalsBalance(1);
      SDL_Delay(650);
    end;
    Player.Close;
  finally
    Player := nil;
    FinalizeMedia;
    Ini.Free;
    SDL_Quit;
  end;
end.
