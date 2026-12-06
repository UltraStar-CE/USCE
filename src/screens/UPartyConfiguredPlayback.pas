unit UPartyConfiguredPlayback;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses UPartyConfiguredRules;

type
  TConfiguredPartyPlayback = record
  private
    FTimeline: TConfiguredEffectTimeline;
    FEligiblePhrases: TConfiguredPhrases;
    FApplied: TConfiguredEffects;
    FPendingVocals: integer;
    FPlaybackRevision: cardinal;
  public
    FirstScoredBeat, LastScoredBeat: integer;
    procedure SongLoaded(const Plan: TConfiguredPartyPlan);
    procedure UpdateEffects;
    procedure ClearEffects;
  end;

function ConfiguredPartyInstruction(const Plan: TConfiguredPartyPlan; SharedFallback: boolean;
  Summary: boolean = false): UTF8String;

implementation

uses Math, SysUtils, UBeatTimer, UGraphic, ULanguage, ULyrics, UMusic, UNote, UPartyRace;

function ConfiguredPartyInstruction(const Plan: TConfiguredPartyPlan; SharedFallback: boolean;
  Summary: boolean): UTF8String;
var
  Goal, Names: UTF8String;
  Effect: TConfiguredEffect;
  Compact: boolean;
  procedure IncludeRule(const Key: UTF8String);
  begin
    Goal := Goal + ' + ' + Language.Translate(Key);
    Compact := true;
  end;
begin
  Compact := false;
  if Plan.Medley > 0 then
  begin
    if Plan.Medley = 2 then Goal := Language.Translate('PARTY_PASS_MICRO_MEDLEY')
    else Goal := Language.Translate('PARTY_PASS_MEDLEY');
    if Summary then
      Goal := Goal + ' x' + IntToStr(Plan.MedleySongs)
    else
    begin
      Goal := StringReplace(Language.Translate('PARTY_MEDLEY_INTRO'), '{mode}', Goal, []);
      Goal := StringReplace(Goal, '{count}', IntToStr(Plan.MedleySongs), []);
    end;
    if Plan.Medley = 2 then
      Goal := Goal + ' (' + StringReplace(Language.Translate('PARTY_ROUND_CLIP_LIMIT'),
        '{seconds}', IntToStr(Plan.MicroSeconds), []) + ')';
    Compact := true;
  end
  else if Plan.Survival = csHold then Goal := Language.Translate('MODE_HOLDTHELINE_NAME')
  else if Plan.Survival = csPerfect then Goal := Language.Translate('PARTY_PERFECT_LINES_NAME')
  else if Plan.Target <> PartyRaceFull then
    Goal := StringReplace(Language.Translate('PARTY_RACE_SHORT_GOAL'), '{target}', IntToStr(Plan.Target), [])
  else if Plan.ShortSong then Goal := Language.Translate('MODE_SHORTSONG_NAME')
  else Goal := Language.Translate('PARTY_OPTION_FULL');
  Compact := Compact or Plan.ShortSong;

  if Plan.Shared then IncludeRule('PARTY_OPTION_SHARED_LINES')
  else if SharedFallback then IncludeRule('PARTY_SHARED_LINES_UNAVAILABLE')
  else if Plan.Voices > 1 then
  begin
    Goal := Goal + ' + ' + StringReplace(Language.Translate('PARTY_TEAM_VOICES_INTRO'),
      '{count}', IntToStr(Plan.Voices), []);
    Compact := true;
  end;
  if Plan.ShortSong and ((Plan.Survival <> csNone) or (Plan.Target <> PartyRaceFull)) then
    IncludeRule('MODE_SHORTSONG_NAME');
  if Plan.Handicap then IncludeRule('MODE_TEAMHANDICAP_NAME');
  case Plan.Cues of
    1: IncludeRule('PARTY_CUES_NO_LYRICS');
    2: IncludeRule('PARTY_CUES_NO_NOTES');
    3: IncludeRule('PARTY_CUES_NONE');
  end;
  if Plan.Choir = 1 then IncludeRule('PARTY_OPTION_CHOIR')
  else if Plan.Choir = 2 then IncludeRule('PARTY_CHOIR_SCORED');
  if Plan.PassMic and (Plan.Medley = 0) then IncludeRule('PARTY_PASS_MIC');
  Names := '';
  for Effect := Low(TConfiguredEffect) to High(TConfiguredEffect) do
    if Plan.Effects[Effect] > 0 then
    begin
      if Names <> '' then Names := Names + ', ';
      Names := Names + Language.Translate(ConfiguredEffectIntro[Effect]);
    end;
  if Names <> '' then
  begin
    if Summary then Exit(Goal + ' + ' + Names);
    Result := StringReplace(Language.Translate('PARTY_RACE_CHALLENGES_INTRO'), '{goal}', Goal, []);
    Exit(StringReplace(Result, '{challenges}', Names, []));
  end;
  if Summary or Compact then Exit(Goal);
  if Plan.Survival = csHold then Exit(Language.Translate('PARTY_HOLD_LINE_INTRO'));
  if Plan.Survival = csPerfect then Exit(Language.Translate('PARTY_PERFECT_LINES_INTRO'));
  if Plan.Target = PartyRaceFull then Exit(Language.Translate('PARTY_RACE_FULL_INTRO'));
  Result := StringReplace(Language.Translate('PARTY_RACE_TARGET_INTRO'), '{target}', IntToStr(Plan.Target), []);
end;

procedure TConfiguredPartyPlayback.SongLoaded(const Plan: TConfiguredPartyPlan);
var
  Line, LastBeat, Count: integer;
  Note: TLineFragment;
  Effect: TConfiguredEffect;
  Hidden: TLyricLineMask;
  Phrase: TConfiguredPhrase;
begin
  Self := Default(TConfiguredPartyPlayback);
  FirstScoredBeat := High(integer);
  LastScoredBeat := Low(integer);
  if not Assigned(CurrentSong) or (Length(CurrentSong.Tracks) = 0) then Exit;
  Count := 0;
  with CurrentSong.Tracks[0] do
  begin
    SetLength(FEligiblePhrases, Length(Lines));
    for Line := 0 to System.High(Lines) do
    begin
      LastBeat := Lines[Line].StartBeat;
      for Note in Lines[Line].Notes do
      begin
        LastBeat := Max(LastBeat, Note.EndBeat);
        if not Note.ScoreExcluded and (Note.Duration > 0) and (ScoreFactor[Note.NoteType] > 0) then
        begin
          FirstScoredBeat := Min(FirstScoredBeat, Note.StartBeat);
          LastScoredBeat := Max(LastScoredBeat, Note.EndBeat);
        end;
      end;
      if (Lines[Line].ScoreValue <= 0) or (LastBeat <= Lines[Line].StartBeat) then Continue;
      FEligiblePhrases[Count].Line := Line;
      FEligiblePhrases[Count].StartBeat := Lines[Line].StartBeat;
      FEligiblePhrases[Count].EndBeat := LastBeat;
      Inc(Count);
    end;
    SetLength(FEligiblePhrases, Count);

    for Effect := Low(TConfiguredEffect) to ceMuteMusic do
      FTimeline.Select(Effect, Plan.Effects[Effect], FEligiblePhrases);
    Hidden := nil;
    if Plan.Effects[ceHideLyrics] > 0 then
    begin
      SetLength(Hidden, Length(Lines));
      for Phrase in FTimeline.HiddenLyrics do Hidden[Phrase.Line] := true;
    end;
  end;
  ScreenSing.SetHiddenLyricLines(Hidden);
  // The preview stream may lack the backing track. Check the singing stream on its first tick.
  FPendingVocals := Plan.Effects[ceMuteVocals];
  FPlaybackRevision := ScreenSing.PlaybackRevision;
end;

procedure TConfiguredPartyPlayback.UpdateEffects;
var Active: TConfiguredEffects;
begin
  if FPendingVocals > 0 then
  begin
    if Assigned(AudioPlayback) and AudioPlayback.HasInstrumentalTrack then
      FTimeline.Select(ceMuteVocals, FPendingVocals, FEligiblePhrases);
    FPendingVocals := 0;
  end;
  Active := FTimeline.AtBeat(LyricsState.MidBeat);
  if FPlaybackRevision <> ScreenSing.PlaybackRevision then
  begin
    // SeekTo clears temporary effects before the next playback sample.
    FPlaybackRevision := ScreenSing.PlaybackRevision;
    FApplied := [];
  end;
  if Active = FApplied then Exit;
  FApplied := Active;
  ScreenSing.SetPerformanceEffects(ceHideLyrics in Active, ceHideNotes in Active,
    ceMuteMusic in Active, ceMuteVocals in Active);
end;

procedure TConfiguredPartyPlayback.ClearEffects;
begin
  if Assigned(ScreenSing) and (FApplied <> []) then ScreenSing.SetPerformanceEffects(false, false, false, false);
  FApplied := [];
end;

end.
