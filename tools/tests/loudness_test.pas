program loudness_test;

{$mode Delphi}

uses {$IFDEF UNIX}cthreads, cwstring,{$ENDIF} Classes, Math, SysUtils, SDL2,
  UIni, UMusic, UPath, UPathUtils, UPlatform, UAudioDecoder_FFmpeg,
  UAudioPlayback_SDL, UAudioPlayback_SoftMixer, UPreviewDiskSnapshot, ULoudness, ULoudnessWorker;

procedure Check(Condition: boolean; const Message: string);
begin
  if not Condition then raise Exception.Create(Message);
end;

type
  TTestMixer = class(TAudioPlayback_SoftMixer);

procedure TestBoost;
var
  Mixer: TTestMixer;
  Src, Dst: array[0..3] of LongInt;
  FloatSrc, FloatDst: array[0..1] of Single;
begin
  // Exercise native output formats even when the SDL disk driver uses S16.
  Mixer := TTestMixer(TTestMixer.NewInstance);
  Mixer.FormatInfo := TAudioFormatInfo.Create(2, 48000, asfS32);
  try
    Src[0] := 500;
    Src[1] := -500;
    Src[2] := High(LongInt);
    Src[3] := Low(LongInt);
    Dst[0] := 100;
    Dst[1] := -100;
    Dst[2] := 10;
    Dst[3] := -10;
    Mixer.MixBuffers(@Dst, @Src, SizeOf(Src), 1.5);
    Check((Dst[0] = 850) and (Dst[1] = -850) and
      (Dst[2] = High(LongInt)) and (Dst[3] = Low(LongInt)), 'S32 boost and saturation');
    Mixer.FormatInfo.Format := asfFloat;
    FloatSrc[0] := 0.25;
    FloatSrc[1] := -0.75;
    FloatDst[0] := 0.25;
    FloatDst[1] := 0;
    Mixer.MixBuffers(@FloatDst, @FloatSrc, SizeOf(FloatSrc), 1.5);
    Check((FloatDst[0] = 0.625) and (FloatDst[1] = -1), 'float boost and saturation');
  finally
    Mixer.FormatInfo.Free;
    Mixer.FreeInstance;
  end;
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

procedure OpenPreview(const Player: IAudioPlayback; const Name: string;
  const SnapshotFile: string = ''; Disk: boolean = false);
var
  Media: TBytes;
  Snapshot: IAudioFileSource;
  FileStream: TFileStream;
  Info: TAudioFileStamp;
begin
  if SnapshotFile <> '' then
    Check(GetAudioFileStamp(Path(SnapshotFile), Info), 'snapshot stamp')
  else
    Check(GetAudioFileStamp(Path(Name), Info), 'original stamp');
  if SnapshotFile <> '' then
    FileStream := TFileStream.Create(SnapshotFile, fmOpenRead or fmShareDenyNone)
  else
    FileStream := TFileStream.Create(Name, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Media, FileStream.Size);
    FileStream.ReadBuffer(Media[0], Length(Media));
  finally
    FileStream.Free;
  end;
  if Disk then
  begin
    Snapshot := TPreviewDiskSnapshot.Create;
    Snapshot.GetStream.WriteBuffer(Media[0], Length(Media));
    Snapshot.GetStream.Position := 0;
    Media := nil;
  end;
  Check(Player.Open(Path(Name), nil, Media, Snapshot, false, 0, 0, false, Info.Modified), 'preview opens');
end;

var
  Player: IAudioPlayback;
  {$IFDEF UNIX}Stamp: TAudioFileStamp;{$ENDIF}
  Backing: IPath;
  I: integer;
begin
  TestBoost;
  TestMeter;
  {$IFDEF UNIX}
  if ParamStr(1) = '--stamp' then
  begin
    Check(not GetAudioFileStamp(Path(ParamStr(2)), Stamp), 'wildcard matched another file');
    Check(GetAudioFileStamp(Path(ParamStr(3)), Stamp) and (Stamp.Size = 7), 'literal name missed');
    Halt(0);
  end;
  {$ENDIF}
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
    if (ParamStr(4) = '--preview') or (ParamStr(4) = '--disk-preview') then
      OpenPreview(Player, ParamStr(1), ParamStr(5), ParamStr(4) = '--disk-preview')
    else
    begin
      if ParamCount >= 4 then
      begin
        Backing := Path(ParamStr(4));
        // Simulate scrolling, then a pause with no new preview to open.
        // A stopped preview must not be cached or change the next song.
        for I := 1 to 4 do
        begin
          OpenPreview(Player, ParamStr(4));
          SDL_Delay(25);
          Player.Stop;
        end;
        SDL_Delay(500);
        OpenPreview(Player, ParamStr(4));
        SDL_Delay(25);
      end;
      Check(Player.Open(Path(ParamStr(1)), Backing), 'audio opens');
    end;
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
