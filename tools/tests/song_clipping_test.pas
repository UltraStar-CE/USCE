program SongClippingTest;
{$mode Delphi}
uses {$IFDEF UNIX}cthreads, cwstring,{$ENDIF} Classes, SysUtils, UMusic, USong, UNote, UPath, ULog, UIni, UFiles;
var Song: TSong; ChartFile: TextFile;
    MedleyRange: TMedley; ClipEnd, OriginalLineEnd: integer; PreviewFrom, PreviewTo: real;
    Reopened: TSong;

procedure Check(Value: boolean; const MessageText: string);
begin
  if not Value then raise Exception.Create(MessageText);
end;

procedure LoadChart(const Notes, Headers: string; AudioLength: real; Clip: boolean = true);
begin
  FreeAndNil(Song);
  AssignFile(ChartFile, IncludeTrailingPathDelimiter(ParamStr(1)) + 'clipping.txt');
  Rewrite(ChartFile);
  Write(ChartFile, '#TITLE:Clipping', LineEnding, '#ARTIST:Test', LineEnding,
    '#MP3:audio.wav', LineEnding, '#BPM:60', LineEnding, Headers, Notes, 'E', LineEnding);
  CloseFile(ChartFile);
  Song := TSong.Create;
  Song.Mult := 1;
  Song.Path := Path(UTF8String(ParamStr(1)));
  Song.FileName := Path('clipping.txt');
  Check(Song.Analyse(false, false, Clip, AudioLength, true, true), 'load clipping fixture: ' + Song.LastError);
end;

procedure CheckNote(LineIndex, NoteIndex: integer; Excluded: boolean);
begin
  Check(Song.Tracks[0].Lines[LineIndex].Notes[NoteIndex].ScoreExcluded = Excluded,
    'clipping must use absolute start and duration, not pitch');
end;

begin
  Log := TLog.Create;

  Ini := TIni.Create;
  ScoreFactor := StandardScoreFactor;
  with TFileStream.Create(IncludeTrailingPathDelimiter(ParamStr(1)) + 'audio.wav', fmCreate) do Free;
  LoadChart(': 0 4 0 low' + LineEnding + ': 4 4 60 high' + LineEnding,
    '', 12);
  CheckNote(0, 0, false);
  CheckNote(0, 1, false);
  Check(Song.Tracks[0].HighestScoredBeat = 8, 'in-bounds high pitch still scores');

  // A second play on the same library entry must replace any cached score key.
  Song.MD5 := 'previous chart';
  Check(Song.Analyse(false, false, true, 12, true, true), 'reload playback chart');
  Check(DeleteFile(IncludeTrailingPathDelimiter(ParamStr(1)) + 'clipping.txt'), 'remove test chart');
  Check((Song.MD5 <> '') and (Song.MD5 <> 'previous chart'), 'score must use the loaded chart');
  {$IFDEF MSWINDOWS}
  Check(Length(Song.MD5) = 32, 'Windows website score digest');
  {$ELSE}
  Check(Song.MD5 = 'unknown', 'preserve non-Windows website score behavior');
  {$ENDIF}

  LoadChart(': 44 3 60 before' + LineEnding + ': 44 4 0 exact' + LineEnding +
    ': 44 5 0 beyond' + LineEnding, '', 12);
  CheckNote(0, 0, false);
  CheckNote(0, 1, true); // Preserve the existing exclusive audio-end boundary.
  CheckNote(0, 2, true);

  LoadChart(': 0 4 60 before start' + LineEnding + ': 8 4 60 at start' + LineEnding,
    '#START:2' + LineEnding, 12);
  CheckNote(0, 0, true);
  CheckNote(0, 1, false);

  LoadChart(': 0 4 60 shifted' + LineEnding, '#GAP:11000' + LineEnding, 12);
  CheckNote(0, 0, true);
  LoadChart(': 0 4 60 shifted' + LineEnding, '#GAP:10000' + LineEnding, 12);
  CheckNote(0, 0, false);

  LoadChart(': 0 4 60 first' + LineEnding + '- 8 40' + LineEnding +
    ': 0 4 60 inside' + LineEnding + ': 8 4 0 outside' + LineEnding,
    '#RELATIVE:YES' + LineEnding, 12);
  Check(Song.Tracks[0].Lines[1].Notes[0].StartBeat = 40, 'relative start is normalized');
  CheckNote(1, 0, false);
  CheckNote(1, 1, true);

  LoadChart(': 0 4 60 first' + LineEnding + '- 8 40' + LineEnding +
    ': 0 4 60 inside' + LineEnding, '#RELATIVE:YES' + LineEnding +
    '#START:10' + LineEnding, 12);
  CheckNote(0, 0, true);
  CheckNote(1, 0, false);

  ScoreFactor[ntFreestyle] := 100;
  LoadChart(': 0 4 60 inside' + LineEnding + ': 48 4 0 outside' + LineEnding, '', 12);
  CheckNote(0, 1, true);
  Check(Song.Tracks[0].HighestScoredBeat = 4, 'positive freestyle weight cannot restore clipped notes');
  LoadChart(': 48 4 60 outside' + LineEnding, '', 12, false);
  CheckNote(0, 0, false);
  LoadChart(': 48 4 60 unknown length' + LineEnding, '', 0);
  CheckNote(0, 0, false);

  ScoreFactor := StandardScoreFactor;
  LoadChart(': 8 4 60 excerpt' + LineEnding,
    '#MEDLEYSTARTBEAT:6' + LineEnding + '#MEDLEYENDBEAT:32' + LineEnding, 18);
  Check(Song.Medley.Source = msTag, 'analysis preserves a tagged instrumental tail');
  Check(Song.TryMedleyRange(18, MedleyRange) and (MedleyRange.Source = msTag) and
    (MedleyRange.StartBeat = 6) and (MedleyRange.EndBeat = 32), 'medley retains its instrumental tail');
  Check(Song.TryMedleyClipEnd(MedleyRange, 0, ClipEnd) and (ClipEnd = 32),
    'full Party medley retains the instrumental tail');
  Check(Song.TryMedleyRange(7, MedleyRange) and (MedleyRange.Source = msCalculated),
    'end outside the audio falls back to a calculated range');
  Check((Song.Medley.Source = msTag) and (Song.Medley.EndBeat = 32),
    'playback fallback leaves the authored tags intact');

  LoadChart(': 8 4 60 playable phrase' + LineEnding + '- 16' + LineEnding +
    ': 80 4 60 after audio end' + LineEnding, '#END:7000' + LineEnding, 18, false);
  Check(Song.TryMedleyRange(0, MedleyRange) and (MedleyRange.Source = msCalculated),
    'a calculated medley can use the playable phrase before the chart end');
  Check(Song.TryMedleyClipEnd(MedleyRange, 0, ClipEnd) and (ClipEnd = 28),
    'full calculated medley must stop at the chart end');
  Check(Song.TryMedleyRange(5, MedleyRange) and
    Song.TryMedleyClipEnd(MedleyRange, 0, ClipEnd) and (ClipEnd = 20),
    'full calculated medley must also stop at the shorter audio end');
  LoadChart(': 20 12 60 extends past audio' + LineEnding, '', 18, false);
  Check(not Song.TryMedleyRange(7, MedleyRange),
    'a note extending beyond the audio cannot make a medley playable');
  LoadChart(': 8 4 60 before chart start' + LineEnding, '#START:6' + LineEnding, 18, false);
  Check(not Song.TryMedleyRange(18, MedleyRange),
    'a note before the chart start cannot make a medley playable');

  LoadChart(': 8 4 60 before chart start' + LineEnding + '- 16' + LineEnding +
    ': 48 4 60 outside timed clip' + LineEnding, '#START:6' + LineEnding, 18, false);
  Check(Song.TryMedleyRange(0, MedleyRange), 'a later phrase is playable in the full medley');
  Check(not Song.TryMedleyClipEnd(MedleyRange, 5, ClipEnd),
    'preflight must not qualify a timed medley on a phrase before #START');
  Check(Song.TryMedleyClipEnd(MedleyRange, 15, ClipEnd) and (ClipEnd = 52),
    'preflight accepts a longer clip containing a playable phrase');

  LoadChart(': 0 2 60 before audio' + LineEnding + ': 8 4 60 excerpt' + LineEnding,
    '#GAP:-1000' + LineEnding, 18, false);
  Check(Song.TryMedleyRange(0, MedleyRange) and (MedleyRange.Source = msCalculated) and
    (MedleyRange.StartBeat = 0), 'calculated medley with a playable note after audio begins');
  Check(Song.TryMedleyRange(18, MedleyRange), 'calculated medley remains playable with known audio length');

  LoadChart(': 2 1 60 before audio' + LineEnding + '- 4' + LineEnding +
    ': 4 4 60 at audio start' + LineEnding + '- 12' + LineEnding +
    ': 16 4 60 next phrase' + LineEnding,
    '#GAP:-1000' + LineEnding + '#MEDLEYSTARTBEAT:2' + LineEnding +
    '#MEDLEYENDBEAT:32' + LineEnding, 18, false);
  Check(Song.TryMedleyRange(18, MedleyRange) and (MedleyRange.Source = msTag) and
    (MedleyRange.StartBeat = 2) and (MedleyRange.EndBeat = 32),
    'tagged medley with a playable note at audio start retains its authored bounds');
  Check(Song.TryMedleyClipEnd(MedleyRange, 1, ClipEnd) and (ClipEnd = 8),
    'timed medley counts from audio start and ignores the earlier phrase');

  LoadChart(': 0 2 60 only before audio' + LineEnding, '#GAP:-1000' + LineEnding, 18, false);
  Check(not Song.TryMedleyRange(0, MedleyRange), 'a wholly negative range is unplayable');

  LoadChart(': 8 4 9 opening' + LineEnding + '- 16' + LineEnding +
    ': 24 8 9 next phrase' + LineEnding,
    '#MEDLEYSTARTBEAT:6' + LineEnding + '#MEDLEYENDBEAT:32' + LineEnding, 12);
  Check(Song.TryMedleyRange(12, MedleyRange), 'select a tagged range with multiple phrases');
  OriginalLineEnd := Song.Tracks[0].Lines[0].EndBeat;
  Check(Song.TryMedleyClipEnd(MedleyRange, 0, ClipEnd) and (ClipEnd = 32),
    'full tagged clip returns its authored endpoint');
  Check(Song.TryMedleyClipEnd(MedleyRange, 4, ClipEnd) and (ClipEnd = 12),
    'a timed medley uses the last complete phrase within the cap');
  Check(Song.Tracks[0].Lines[0].EndBeat = OriginalLineEnd,
    'choosing a medley clip must not change lyric line boundaries');

  LoadChart(': 8 4 60 excerpt' + LineEnding, '#MEDLEYSTARTBEAT:16' + LineEnding +
    '#MEDLEYENDBEAT:32' + LineEnding, 18);
  Check(Song.TryMedleyRange(18, MedleyRange) and (MedleyRange.Source = msCalculated),
    'tagged range without scoring notes falls back');
  Check(SaveSong(Song, Song.Tracks, Song.Path.Append(Path('resaved.txt')), false) = ssrOK,
    'save after calculating a medley');
  Reopened := TSong.Create;
  try
    Reopened.Mult := 1;
    Reopened.Path := Song.Path;
    Reopened.FileName := Path('resaved.txt');
    Check(Reopened.Analyse and (Reopened.Medley.Source = msTag) and
      (Reopened.Medley.StartBeat = 16) and (Reopened.Medley.EndBeat = 32),
      'saving an unrelated edit preserves the authored medley tags');
    Reopened.GetPreviewRange(18, PreviewFrom, PreviewTo);
    Check(Abs(PreviewFrom - 4.0) < 0.0001, 'saving preserves the tagged preview start');
  finally
    Reopened.Free;
  end;

  LoadChart(': 8 4 60 excerpt' + LineEnding,
    '#MEDLEYSTARTBEAT:16' + LineEnding + '#MEDLEYENDBEAT:bad' + LineEnding, 18);
  Check(Song.Analyse, 'read headers without notes');
  Song.GetPreviewRange(18, PreviewFrom, PreviewTo);
  Check(Abs(PreviewFrom - 4.0) < 0.0001, 'legacy preview uses the start without a valid end tag');

  Ini.Free;
  Ini := nil;
  Song.Free;
  CurrentSong := nil;
  Log.Free;
  Log := nil;
  WriteLn('PASS: audio and scoring clipping, authored medley fallback, save round trip and legacy preview');
end.
