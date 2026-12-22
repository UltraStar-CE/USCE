unit UPartyConfiguredPlayback;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses UPartyConfiguredRules, UPartyOptions;

type
  TConfiguredPartyPlayback = record
  private
    FTimeline: TConfiguredEffectTimeline;
    FEligiblePhrases: TConfiguredPhrases;
    FTimedMute: TPartyTimedMute;
    FUseTimer: boolean;
    FApplied: TConfiguredEffects;
    FPendingVocals: integer;
    FPlaybackRevision: cardinal;
  public
    FirstScoredBeat, LastScoredBeat: integer;
    procedure SongLoaded(const Plan: TConfiguredPartyPlan);
    procedure Restart;
    procedure UpdateEffects;
    procedure ClearEffects;
  end;

function ConfiguredPartyInstruction(const Plan: TConfiguredPartyPlan; SharedFallback: boolean): UTF8String;

function ConfiguredPartyCaption(const Schema: TPartyModeOptions; const Values: TPartyOptionValues;
  const Plan: TConfiguredPartyPlan): UTF8String;

implementation

uses Math, SysUtils, UBeatTimer, UGraphic, ULanguage, ULyrics, UMusic, UNote, UPartyRace;

function ConfiguredPartyCaption(const Schema: TPartyModeOptions; const Values: TPartyOptionValues;
  const Plan: TConfiguredPartyPlan): UTF8String;
var
  Pending, ShortGoal: boolean;
  Target, Upper, Medley, Count, Seconds, Cues, Lead, Extra: integer;
  Effect: TConfiguredEffect;
  function Value(const Key: UTF8String; Actual: integer): integer;
  var I: integer;
  begin
    if not Pending then Exit(Actual);
    for I := 0 to Min(High(Schema), High(Values)) do
      if Schema[I].Key = Key then Exit(Values[I]);
    Result := 0;
  end;
  function Points(N: integer): UTF8String;
  begin
    if N = PartyRaceFull then Exit(Language.Translate('PARTY_OPTION_FULL'));
    Result := IntToStr(N);
  end;
  procedure Detail(const Text: UTF8String);
  begin
    Inc(Extra);
    if Extra = 1 then Result := Result + ' / ' + Text;
  end;
begin
  // Preview selected bounds without drawing a random plan while navigating.
  Pending := Plan.Voices = 0;
  Extra := 0;
  ShortGoal := false;
  Target := Value('min_target', Plan.Target);
  Upper := Value('max_target', Plan.Target);
  Medley := Value('pass_medley', Plan.Medley);
  if Medley <> 0 then
  begin
    Count := Value('medley_songs', Plan.MedleySongs);
    Seconds := Value('micro_seconds', Plan.MicroSeconds);
    if Medley = 2 then
      Result := Language.Translate('PARTY_PASS_MICRO_MEDLEY') + ' ' + IntToStr(Count) + ' x ' + IntToStr(Seconds) + 's'
    else
      Result := Language.Translate('PARTY_PASS_MEDLEY') + ' ' +
        Format(Language.Translate('PARTY_ROUND_CLIP_COUNT'), [Count]);
  end
  else if Value('hold_the_line', Ord(Plan.Survival = csHold)) <> 0 then
    Result := Language.Translate('MODE_HOLDTHELINE_NAME')
  else if Value('perfect_lines', Ord(Plan.Survival = csPerfect)) <> 0 then
    Result := Language.Translate('PARTY_PERFECT_LINES_NAME')
  else if Target <> Upper then Result := Points(Target) + ' - ' + Points(Upper)
  else if (Target = PartyRaceFull) and (Value('short_song', Ord(Plan.ShortSong)) <> 0) then
  begin
    ShortGoal := true;
    Result := Language.Translate('MODE_SHORTSONG_NAME');
  end
  else if Target = PartyRaceFull then Result := Points(Target)
  else Result := StringReplace(Language.Translate('PARTY_RACE_SHORT_GOAL'), '{target}', Points(Target), []);
  Cues := Value('cues', Plan.Cues);
  Lead := Value('blind_lead', Plan.BlindLead);
  if (Lead > 0) and (Cues and 2 = 0) then
    Detail(Language.Translate('MODE_BLIND_NAME') + ' +' + IntToStr(Lead));
  case Cues of
    1: Detail(Language.Translate('PARTY_CUES_NO_LYRICS'));
    2: Detail(Language.Translate('PARTY_CUES_NO_NOTES'));
    3: Detail(Language.Translate('PARTY_CUES_NONE'));
  end;
  if Value('handicap', Ord(Plan.Handicap)) <> 0 then Detail(Language.Translate('MODE_TEAMHANDICAP_NAME'));
  if (Value('short_song', Ord(Plan.ShortSong)) <> 0) and not ShortGoal then
    Detail(Language.Translate('MODE_SHORTSONG_NAME'));
  if (Medley = 0) and (Value('pass_mic', Ord(Plan.PassMic)) <> 0) then Detail(Language.Translate('PARTY_PASS_MIC'));
  if Value('shared_lines', Ord(Plan.Shared)) <> 0 then Detail(Language.Translate('PARTY_OPTION_SHARED_LINES'));
  if Value('choir', Ord(Plan.Choir)) <> 0 then Detail(Language.Translate('PARTY_OPTION_CHOIR'));
  if Value('team_voices', Plan.Voices) > 1 then
    Detail(StringReplace(Language.Translate('PARTY_TEAM_VOICES_INTRO'), '{count}',
      IntToStr(Value('team_voices', Plan.Voices)), []));
  for Effect := Low(TConfiguredEffect) to High(TConfiguredEffect) do
  begin
    Count := Value(ConfiguredEffectKeys[Effect], Plan.Effects[Effect]);
    if Count > 0 then
    begin
      if Pending then
        Detail(StringReplace(Language.Translate('PARTY_OPTION_' + UpperCase(ConfiguredEffectKeys[Effect])),
          '%', IntToStr(Count) + '%', []))
      else
        Detail(Language.Translate('PARTY_DROP_' + UpperCase(ConfiguredEffectKeys[Effect])));
    end;
  end;
  if Plan.TimedMute or (Pending and (Value('mute_music', 0) = PartyMuteIntervals)) then Detail(Language.Translate('MODE_DEAF_NAME'));
  for Count := 0 to Min(High(Schema), High(Values)) do
    if Values[Count] = 1 then
    begin
      if Schema[Count].Key = 'key_change' then Detail(Language.Translate('PARTY_RANDOM_KEY'));
      if Schema[Count].Key = 'speed_changes' then Detail(Language.Translate('PARTY_RANDOM_SPEED'));
    end;
  if Extra > 1 then Result := Result + ' (+' + IntToStr(Extra - 1) + ')';
end;

function ConfiguredPartyInstruction(const Plan: TConfiguredPartyPlan; SharedFallback: boolean): UTF8String;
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
    Goal := StringReplace(Language.Translate('PARTY_MEDLEY_INTRO'), '{mode}', Goal, []);
    Goal := StringReplace(Goal, '{count}', IntToStr(Plan.MedleySongs), []);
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
  if Plan.TimedMute then IncludeRule('MODE_DEAF_NAME');
  if Plan.BlindLead > 0 then
  begin
    Goal := Goal + ' + ' + Language.Translate('PARTY_OPTION_BLIND_LEAD') + ': ' + IntToStr(Plan.BlindLead);
    Compact := true;
  end;
  case Plan.Cues of
    1: IncludeRule('PARTY_CUES_NO_LYRICS');
    2: IncludeRule('PARTY_CUES_NO_NOTES');
    3: IncludeRule('PARTY_CUES_NONE');
  end;
  if Plan.Choir then IncludeRule('PARTY_OPTION_CHOIR');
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
    Result := StringReplace(Language.Translate('PARTY_RACE_CHALLENGES_INTRO'), '{goal}', Goal, []);
    Exit(StringReplace(Result, '{challenges}', Names, []));
  end;
  if Compact then Exit(Goal);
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
  FUseTimer := Plan.TimedMute;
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

procedure TConfiguredPartyPlayback.Restart;
begin
  // Keep the drawn phrase masks. Only the wall-clock mute cycle starts over.
  FTimedMute := Default(TPartyTimedMute);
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
  if FUseTimer then
  begin
    FTimedMute.AdvanceMute(GetTickCount64);
    if FTimedMute.Muted then Active := Active + [ceMuteMusic, ceMuteVocals];
  end;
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
