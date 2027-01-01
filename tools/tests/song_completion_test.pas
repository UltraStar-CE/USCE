program SongCompletionTest;
{$mode Delphi}
uses {$IFDEF UNIX}cthreads, cwstring,{$ENDIF} Classes, SysUtils, UMusic, USong, UNote, UPath, UTextEncoding, ULog, UVoiceParts;

var Song: TSong; ChartFile: TextFile; I, Weight: integer; Chart: string;
    Kind: TNoteType; BaseNote, TailMarker: char;
    MaxLineScore, PartialLine: real;
const Markers: array[TNoteType] of char = ('F', ':', '*', 'R', 'G');

procedure Check(Value: boolean; const MessageText: string);
begin
  if not Value then raise Exception.Create(MessageText);
end;

procedure LoadChart(const Notes: string; Voices: integer = 1);
begin
  FreeAndNil(Song);
  AssignFile(ChartFile, IncludeTrailingPathDelimiter(ParamStr(1)) + 'completion.txt');
  Rewrite(ChartFile);
  Write(ChartFile, Notes, 'E', LineEnding);
  CloseFile(ChartFile);
  Song := TSong.Create;
  Song.Path := Path(UTF8String(ParamStr(1)));
  Song.FileName := Path('completion.txt');
  Song.VoiceCount := Voices;
  Song.BPM := 240;
  Check(Song.LoadSong(false), 'load completion fixture: ' + Song.LastError);
end;

procedure CheckVoiceMarker(const Marker: string; ExpectedVoices: integer;
  const ThirdMarker: string = 'P3');
var Stream: TMemTextFileStream;
begin
  FreeAndNil(Song);
  Song := TSong.Create;
  Song.Path := Path(UTF8String(ParamStr(1)));
  Song.FileName := Path('marker.txt');
  Song.Mult := 1;
  TFileStream.Create(Song.Path.Append(Path('marker.mp3')).ToNative, fmCreate).Free;
  AssignFile(ChartFile, Song.Path.Append(Song.FileName).ToNative);
  Rewrite(ChartFile);
  WriteLn(ChartFile, '#TITLE:Marker');
  WriteLn(ChartFile, '#ARTIST:Test');
  WriteLn(ChartFile, '#MP3:marker.mp3');
  WriteLn(ChartFile, '#BPM:120');
  WriteLn(ChartFile);
  WriteLn(ChartFile, Marker);
  WriteLn(ChartFile, ': 0 4 60 one');
  WriteLn(ChartFile, 'P2');
  WriteLn(ChartFile, ': 0 4 60 two');
  WriteLn(ChartFile, ThirdMarker);
  WriteLn(ChartFile, ': 0 4 60 three');
  WriteLn(ChartFile, 'E');
  CloseFile(ChartFile);
  Stream := TMemTextFileStream.Create(Song.Path.Append(Song.FileName), fmOpenRead);
  try
    Check(Song.ReadRefreshHeader(Stream, encUTF8, ''), 'marker header: ' + Marker);
  finally
    Stream.Free;
  end;
  Check((Song.VoiceCount = ExpectedVoices) and (Song.isDuet = (ExpectedVoices > 1)),
    'marker header voice count: ' + Marker + '/' + ThirdMarker + ' got ' + IntToStr(Song.VoiceCount));
  if ExpectedVoices > 1 then
  begin
    Check(Song.LoadSong(false), 'valid multi-voice chart: ' + ThirdMarker);
    Check(Length(Song.Tracks) = ExpectedVoices, 'allocated voice count');
    Check(Song.Tracks[2].HighestScoredBeat = 4, 'note assigned to third voice');
  end
  else
  begin
    // Also cover stale duet metadata from a previous scan.
    Song.isDuet := true;
    Song.VoiceCount := 3;
    Check(not Song.LoadSong(false), 'invalid marker must fail safely');
    Check(Song.LastError = 'ERROR_CORRUPT_SONG_VOICE', 'invalid marker diagnostic');
  end;
end;

procedure CheckLastLine(Track: integer);
var L: integer;
begin
  for L := 0 to High(Song.Tracks[Track].Lines) do
    Check(Song.Tracks[Track].Lines[L].LastLine = (L = High(Song.Tracks[Track].Lines)),
      'only the actual final lyric line fades');
end;

begin
  Log := TLog.Create;
  ScoreFactor := StandardScoreFactor;
  CheckVoiceMarker('P1', 3);
  CheckVoiceMarker('P1', 3, '  P3');
  CheckVoiceMarker('P1', 3, #9 + 'P3');
  CheckVoiceMarker(' P1', 1);
  CheckVoiceMarker(#9 + 'P1', 1);
  CheckVoiceMarker('p1', 1);
  LoadChart(': 0 4 60 sung' + LineEnding + '- 8' + LineEnding +
    'F 8 8 60 freestyle' + LineEnding);
  Check(Song.Tracks[0].HighestScoredBeat = 4, 'freestyle tail does not delay completion');
  CheckLastLine(0);

  LoadChart('P1' + LineEnding + ': 0 4 60 sung' + LineEnding +
    'P2' + LineEnding + ': 0 4 0 sung' + LineEnding + '- 8' + LineEnding +
    'F 8 8 60 freestyle' + LineEnding, 2);
  Check(60 + Song.Tracks[0].PitchLabelOffset = 0, 'absolute MIDI C4 on initial load');
  Check(Song.Tracks[1].PitchLabelOffset = 0, 'relative C4 ignores freestyle tail');

  Chart := '';
  for I := 1 to SupportedSongVoices do
    Chart := Chart + 'P' + IntToStr(I) + LineEnding +
      ': 0 ' + IntToStr(I * 4) + ' 60 sung' + LineEnding + '- 104' + LineEnding +
      'F 104 8 60 tail' + LineEnding;
  LoadChart(Chart, SupportedSongVoices);
  for I := 0 to High(Song.Tracks) do
  begin
    Check(Song.Tracks[I].HighestScoredBeat = (I + 1) * 4, 'independent N-voice boundary');
    CheckLastLine(I);
  end;

  ScoreFactor[ntNormal] := 0;
  LoadChart('R 0 4 60 rap' + LineEnding + '- 8' + LineEnding + ': 8 8 60 zero weight' + LineEnding);
  Check(Song.Tracks[0].HighestScoredBeat = 4, 'zero-weight tail does not delay completion');
  CheckLastLine(0);
  ScoreFactor := StandardScoreFactor;
  ScoreFactor[ntFreestyle] := 100;
  LoadChart('F 0 8 60 weighted freestyle' + LineEnding);
  Check(Song.Tracks[0].HighestScoredBeat = 8, 'positive freestyle weight can score');

  ScoreFactor[ntFreestyle] := 5;
  LoadChart(': 0 800 60 sung' + LineEnding + '- 804' + LineEnding +
    'F 804 2 60 quiet freestyle' + LineEnding);
  MaxLineScore := (MAX_SONG_SCORE - MAX_SONG_LINE_BONUS) *
    (Song.Tracks[0].Lines[1].ScoreValue / Song.Tracks[0].ScoreValue);
  Check((MaxLineScore > 0) and (MaxLineScore <= 2), 'low-weight freestyle regression fixture');
  Check(CalculateLinePerfection(0, MaxLineScore) = 0, 'silent freestyle earns no line bonus');
  PartialLine := CalculateLinePerfection(MaxLineScore / 2, MaxLineScore);
  Check((PartialLine >= 0.5) and (PartialLine < 0.55), 'partial freestyle is not perfect');
  Check(CalculateLinePerfection(MaxLineScore, MaxLineScore) = 1, 'sung freestyle can earn full bonus');
  Check(CalculateLinePerfection(98, 100) = 1, 'normal lines keep the two-point grace');

  ScoreFactor := StandardScoreFactor;
  LoadChart('F 0 8 60 no score' + LineEnding);
  Check(Song.Tracks[0].HighestScoredBeat = Low(Integer), 'no scored notes has no time boundary');
  CheckLastLine(0);
  LoadChart(': -16 4 60 negative beat' + LineEnding);
  Check(Song.Tracks[0].HighestScoredBeat = -12, 'negative scoring boundary is retained');
  LoadChart(': 0 40 60 long note' + LineEnding + '- 8' + LineEnding + ': 8 4 60 short note' + LineEnding);
  Check(Song.Tracks[0].HighestScoredBeat = 40, 'earlier overlapping line can finish last');

  LoadChart(': 0 4 60 before' + LineEnding + '- 8' + LineEnding +
    ': 8 4 60 inside' + LineEnding + '- 16' + LineEnding +
    ': 16 4 60 outside' + LineEnding);
  Song.Medley.StartBeat := 8;
  Song.Medley.EndBeat := 16;
  Song.SetMedleyMode;
  Check(Song.Tracks[0].HighestScoredBeat = 12, 'medley rebuilds its scoring boundary');
  Check(Song.Tracks[0].Lines[0].Notes[0].ScoreExcluded, 'medley excludes earlier notes');
  CheckLastLine(0);

  // The last lyric line stays final regardless of whether its type scores.
  for Kind := Low(TNoteType) to High(TNoteType) do
    for Weight := 0 to 1 do
    begin
      ScoreFactor := StandardScoreFactor;
      ScoreFactor[Kind] := Weight * 100;
      if Kind = ntGolden then BaseNote := 'R' else BaseNote := '*';
      TailMarker := Markers[Kind];
      LoadChart(BaseNote + ' 0 4 9 scored' + LineEnding + '- 8' + LineEnding +
        TailMarker + ' 8 8 9 tail' + LineEnding);
      if Weight = 0 then
        Check(Song.Tracks[0].HighestScoredBeat = 4, 'zero-weight final type is ignored')
      else
        Check(Song.Tracks[0].HighestScoredBeat = 16, 'positive-weight final type is required');
      CheckLastLine(0);
    end;

  ScoreFactor := StandardScoreFactor;
  LoadChart(': 0 4 9 first' + LineEnding + '- 8' + LineEnding +
    ': 8 4 9 scored' + LineEnding + 'F 12 8 9 unscored tail in same line' + LineEnding);
  Check(Song.Tracks[0].HighestScoredBeat = 12, 'mixed final line ignores only its unscored tail');
  CheckLastLine(0);

  ScoreFactor[ntNormal] := 0;
  ScoreFactor[ntRap] := 0;
  LoadChart('* 0 4 9 scored' + LineEnding + '- 8' + LineEnding +
    'F 8 4 9 freestyle' + LineEnding + '- 16' + LineEnding +
    ': 16 4 9 disabled normal' + LineEnding + '- 24' + LineEnding +
    'R 24 4 9 disabled rap' + LineEnding);
  Check(Song.Tracks[0].HighestScoredBeat = 4, 'multiple non-scoring final lines do not delay completion');
  CheckLastLine(0);

  ScoreFactor := StandardScoreFactor;
  ScoreFactor[ntFreestyle] := 100;
  LoadChart(': 0 4 9 before' + LineEnding + ': 8 4 9 inside' + LineEnding +
    ': 16 4 9 excluded tail' + LineEnding);
  Song.Medley.StartBeat := 8;
  Song.Medley.EndBeat := 16;
  Song.SetMedleyMode;
  Check(Song.Tracks[0].Lines[0].Notes[2].ScoreExcluded, 'excluded tail remains in final lyric line');
  Check(Song.Tracks[0].Lines[0].Notes[2].NoteType = ntFreestyle, 'medley converts excluded tail to freestyle');
  Check(Song.Tracks[0].HighestScoredBeat = 12, 'excluded freestyle cannot score even with positive weight');
  CheckLastLine(0);

  Song.Free;
  CurrentSong := nil;
  Log.Free;
  Log := nil;
  WriteLn('PASS: lyric endings, 24 voices, scoring weights, excluded notes, negative beats and medleys');
end.
