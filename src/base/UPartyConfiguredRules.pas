unit UPartyConfiguredRules;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses UPartyOptions, UPartyRoundResults;

type
  TConfiguredPartyKind = (cpkNone, cpkHandicap, cpkRandom);
  TConfiguredSurvival = (csNone, csHold, csPerfect);
  TConfiguredEffect = (ceHideLyrics, ceHideNotes, ceMuteMusic, ceMuteVocals);
  TConfiguredEffects = set of TConfiguredEffect;
  TConfiguredCoverage = array[TConfiguredEffect] of integer;

  TConfiguredPartyPlan = record
    Choir, TimedMute: boolean;
    Target, Voices, Cues, BlindLead, Medley, MedleySongs, MicroSeconds: integer;
    Handicap, ShortSong, Shared, PassMic: boolean;
    Survival: TConfiguredSurvival;
    Effects: TConfiguredCoverage;
    function CanShareLines: boolean;
  end;

  TConfiguredSurvivalState = record
    Eliminated, Frozen: TPartyRoundScores;
    Checkpoint, Active, LastBeat, LastLine: integer;
    Evaluated: boolean;
    procedure Start(Teams: integer);
    procedure Eliminate(const Failed: array of boolean; const Scores: TPartyRoundScores);
    function Ranking(const Scores: TPartyRoundScores): AParty_TeamRanking;
  end;

  TPartyTimedMute = record
    Muted: boolean;
    MuteDeadline: QWord;
    function AdvanceMute(NowMs: QWord): boolean;
  end;

  TConfiguredPhrase = record
    Line, StartBeat, EndBeat: integer;
  end;
  TConfiguredPhrases = array of TConfiguredPhrase;
  TConfiguredEffectTimeline = record
  private
    FSpans: array[TConfiguredEffect] of TConfiguredPhrases;
  public
    procedure Select(Kind: TConfiguredEffect; Coverage: integer; const Phrases: TConfiguredPhrases);
    function AtBeat(Beat: double): TConfiguredEffects;
    function HiddenLyrics: TConfiguredPhrases;
  end;

const
  PartyMuteIntervals = -1;
  ConfiguredEffectKeys: array[TConfiguredEffect] of UTF8String =
    ('hide_lyrics', 'hide_notes', 'mute_music', 'mute_vocals');
  ConfiguredEffectIntro: array[TConfiguredEffect] of UTF8String =
    ('PARTY_LINE_LYRICS', 'PARTY_LINE_NOTES', 'PARTY_LINE_MUSIC', 'PARTY_LINE_VOCALS');

function ConfiguredPartyOptions(Kind: TConfiguredPartyKind; MaxVoices: integer;
  ScoredChoir, Speed: boolean): TPartyModeOptions;
function DrawConfiguredPartyPlan(Kind: TConfiguredPartyKind; const Schema: TPartyModeOptions;
  const Values: TPartyOptionValues): TConfiguredPartyPlan;
function DrawConfiguredTarget(Minimum, Maximum: integer; Draw: double): integer;
function ConfiguredHoldThreshold(Beat, FirstBeat, LastBeat: integer): double;
function ConfiguredPastHalfway(PhraseEnd, First, Last: double): boolean;
function ConfiguredPartyBlockReason(const Plan: TConfiguredPartyPlan): UTF8String;

function RandomPartySchema(const Options: TPartyModeOptions): TPartyModeOptions;

implementation

uses Math, SysUtils, UPartyRace;

function RandomPartySchema(const Options: TPartyModeOptions): TPartyModeOptions;
var I: integer;
begin
  // Random allows these challenges in the pool. Manual rounds keep neutral defaults.
  Result := Copy(Options);
  for I := 0 to High(Result) do
    with Result[I] do
    begin
      if RandomValue <> 0 then DefaultValue := RandomValue
      else if Key = 'personal_performance' then DefaultValue := 1;
    end;
end;

function TConfiguredPartyPlan.CanShareLines: boolean;
begin
  Result := (Voices = 1) and not PassMic and (Survival = csNone) and not Handicap;
end;

function ConfiguredPartyOptions(Kind: TConfiguredPartyKind; MaxVoices: integer;
  ScoredChoir, Speed: boolean): TPartyModeOptions;
  procedure Add(const Key, LabelText: UTF8String; const Values: TPartyOptionValues;
    DefaultValue: integer; const Labels: TPartyOptionLabels = nil; const Maximum: UTF8String = ''; RandomValue: integer = 0);
  var I: integer;
  begin
    I := Length(Result);
    SetLength(Result, I + 1);
    Result[I].Key := Key;
    Result[I].LabelText := LabelText;
    Result[I].Values := Values;
    Result[I].DefaultValue := DefaultValue;
    Result[I].ValueLabels := Labels;
    Result[I].MaximumKey := Maximum;
    Result[I].RandomValue := RandomValue;
  end;
  procedure Toggle(const Key, LabelText: UTF8String);
  begin
    Add(Key, LabelText, [0, 1], 0, ['OPTION_VALUE_OFF', 'PARTY_RULE_AVAILABLE'], '', 1);
  end;
  function Numeric(First, Last, Step: integer): TPartyOptionValues;
  var I: integer;
  begin
    Result := nil;
    SetLength(Result, (Last - First) div Step + 1);
    for I := 0 to High(Result) do Result[I] := First + I * Step;
  end;
  function FullLabels(Length_: integer): TPartyOptionLabels;
  begin
    Result := nil;
    SetLength(Result, Length_);
    Result[Length_ - 1] := 'PARTY_OPTION_FULL';
  end;
var Effect: TConfiguredEffect;
begin
  Result := nil;
  if Kind <> cpkRandom then Exit;
  Add('min_target', 'PARTY_OPTION_MIN_TARGET_SCORE', Numeric(1000, 10000, 1000), 1000, FullLabels(10), 'max_target');
  Add('max_target', 'PARTY_OPTION_MAX_TARGET_SCORE', Numeric(1000, 10000, 1000), 10000, FullLabels(10));
  for Effect := Low(TConfiguredEffect) to High(TConfiguredEffect) do
  begin
    if Effect = ceMuteMusic then
      Add('mute_music', 'PARTY_OPTION_MUTE_MUSIC', [0, PartyMuteIntervals, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100],
        0, ['OPTION_VALUE_OFF', 'MODE_DEAF_NAME'], '', 100)
    else
      Add(ConfiguredEffectKeys[Effect], 'PARTY_OPTION_' + UpperCase(ConfiguredEffectKeys[Effect]), Numeric(0, 100, 10), 0, nil, '', 100);
    // Keep 1..10 representable for configurations saved before coverage was independent.
    Add(ConfiguredEffectKeys[Effect] + '_coverage', 'PARTY_LINE_COVERAGE',
      [0,1,2,3,4,5,6,7,8,9,10,15,20,25,30,35,40,45,50,55,60,65,70,75,80,85,90,95,100], 10);
    Result[High(Result)].CoverageFor := ConfiguredEffectKeys[Effect];
  end;
  Toggle('hold_the_line', 'MODE_HOLDTHELINE_NAME');
  Toggle('perfect_lines', 'PARTY_PERFECT_LINES_NAME');
  Add('team_voices', 'PARTY_OPTION_TEAM_VOICES', Numeric(1, MaxVoices, 1), 1, nil, '', Min(2, MaxVoices));
  Toggle('handicap', 'MODE_TEAMHANDICAP_NAME');
  Add('cues', 'PARTY_OPTION_CUES', [0, 1, 2, 3], 0,
    ['PARTY_CUES_ALL', 'PARTY_CUES_NO_LYRICS', 'PARTY_CUES_NO_NOTES', 'PARTY_CUES_NONE'], '', 3);
  Add('blind_lead', 'PARTY_OPTION_BLIND_LEAD', [0, 250, 500, 750, 1000], 0, ['OPTION_VALUE_OFF'], '', 500);
  Toggle('shared_lines', 'PARTY_OPTION_SHARED_LINES');
  if ScoredChoir then
    Add('choir', 'PARTY_OPTION_CHOIR', [0, 2], 0, ['OPTION_VALUE_OFF', 'OPTION_VALUE_ON'], '', 2);
  Toggle('short_song', 'MODE_SHORTSONG_NAME');
  Toggle('pass_mic', 'PARTY_PASS_MIC');
  Add('pass_medley', 'PARTY_OPTION_MEDLEY', [0, 1, 2, 3], 0,
    ['OPTION_VALUE_OFF', 'PARTY_PASS_MEDLEY', 'PARTY_PASS_MICRO_MEDLEY', 'PARTY_MEDLEY_EITHER'], '', 3);
  Add('medley_songs', 'PARTY_MEDLEY_CLIPS', Numeric(2, 99, 1), 3);
  Add('micro_seconds', 'PARTY_MEDLEY_CLIP_SECONDS', [8, 12, 16], 12);
  if Speed then
  begin
    Add('speed_changes', 'PARTY_SPEED_CHANGES', [0, 1], 0, ['OPTION_VALUE_OFF', 'OPTION_VALUE_ON'], '', 1);
    Add('speed_highscores', 'PARTY_SPEED_HIGHSCORES', [0, 1], 0, ['OPTION_VALUE_OFF', 'OPTION_VALUE_ON']);
    Add('key_change', 'PARTY_KEY_CHANGE', [0, 1], 0, ['OPTION_VALUE_OFF', 'OPTION_VALUE_ON'], '', 1);
  end;
end;

function DrawConfiguredTarget(Minimum, Maximum: integer; Draw: double): integer;
var First, Last, Count: integer; FullChance: double;
begin
  First := Max(1000, Minimum);
  Last := Max(First, Maximum);
  if First = Last then Exit(First);
  if Last = PartyRaceFull then
  begin
    FullChance := 0.5;
    if Minimum > 1000 then
      FullChance := FullChance + 0.5 * Minimum / PartyRaceFull;
    if Draw < FullChance then Exit(PartyRaceFull);
    Draw := (Draw - FullChance) / (1 - FullChance);
    Last := PartyRaceFull - 1000;
  end;
  Count := (Last - First) div 1000 + 1;
  Result := First + 1000 * Min(Count - 1, Floor(Draw * Count));
end;

function DrawConfiguredPartyPlan(Kind: TConfiguredPartyKind; const Schema: TPartyModeOptions;
  const Values: TPartyOptionValues): TConfiguredPartyPlan;
  function Option(const Key: UTF8String; DefaultValue: integer = 0): integer;
  var I: integer;
  begin
    for I := 0 to Min(High(Schema), High(Values)) do
      if Schema[I].Key = Key then Exit(Values[I]);
    Result := DefaultValue;
  end;
var Effect: TConfiguredEffect; Chance, Minimum, Maximum: integer;
begin
  Result := Default(TConfiguredPartyPlan);
  Result.Voices := 1;
  if Kind = cpkNone then Exit;
  Result.Target := PartyRaceFull;
  if Kind = cpkHandicap then Result.Handicap := true;
  if Kind <> cpkRandom then Exit;
  if Option('hold_the_line') <> 0 then Result.Survival := csHold;
  if (Option('perfect_lines') <> 0) and ((Result.Survival = csNone) or (Random(2) = 1)) then
    Result.Survival := csPerfect;
  Result.Handicap := Option('handicap') <> 0;
  Result.ShortSong := Option('short_song') <> 0;
  Result.Voices := Option('team_voices', 1);
  Result.TimedMute := Option('mute_music') = PartyMuteIntervals;
  Result.Cues := Option('cues');
  if Result.Cues and 2 = 0 then Result.BlindLead := Option('blind_lead');
  Result.Shared := Option('shared_lines') <> 0;
  Result.Choir := Option('choir') = 2;
  Result.Medley := Option('pass_medley');
  if Result.Medley = 3 then Result.Medley := 1 + Random(2);
  Result.MedleySongs := Option('medley_songs', 3);
  Result.MicroSeconds := Option('micro_seconds', 12);
  Result.PassMic := (Option('pass_mic') <> 0) or (Result.Medley <> 0);
  if (Result.Medley = 0) and (Result.Survival = csNone) then
  begin
    Minimum := Option('min_target');
    Maximum := Option('max_target', PartyRaceFull);
    if Max(1000, Minimum) = Maximum then Result.Target := Maximum
    else Result.Target := DrawConfiguredTarget(Minimum, Maximum, Random);
  end;
  for Effect := Low(TConfiguredEffect) to High(TConfiguredEffect) do
  begin
    Chance := Option(ConfiguredEffectKeys[Effect]);
    if (Chance = 100) or ((Chance > 0) and (Random(100) < Chance)) then
      Result.Effects[Effect] := Option(ConfiguredEffectKeys[Effect] + '_coverage', Chance div 10);
  end;
end;

function ConfiguredPartyBlockReason(const Plan: TConfiguredPartyPlan): UTF8String;
begin
  if (Plan.Medley <> 0) and ((Plan.Voices > 1) or (Plan.Survival <> csNone) or
     Plan.Handicap or Plan.ShortSong or Plan.Choir) then
    Exit('PARTY_MEDLEY_RULE_INCOMPATIBLE');
  if (Plan.Voices > 1) and (Plan.Survival <> csNone) then
    Exit('PARTY_DUET_SURVIVAL_INCOMPATIBLE');
  Result := '';
end;

procedure TConfiguredSurvivalState.Start(Teams: integer);
begin
  Self := Default(TConfiguredSurvivalState);
  SetLength(Eliminated, Teams);
  SetLength(Frozen, Teams);
  Active := Teams;
  LastBeat := Low(integer);
end;

procedure TConfiguredSurvivalState.Eliminate(const Failed: array of boolean; const Scores: TPartyRoundScores);
var Team, Wave: integer;
begin
  Wave := Checkpoint + 1;
  for Team := 0 to High(Eliminated) do
    if Failed[Team] and (Eliminated[Team] = 0) then
    begin
      Checkpoint := Wave;
      Eliminated[Team] := Wave;
      Frozen[Team] := Scores[Team];
      Dec(Active);
    end;
end;

function TConfiguredSurvivalState.Ranking(const Scores: TPartyRoundScores): AParty_TeamRanking;
var Team: integer; Levels: TPartyRoundScores;
begin
  Levels := Copy(Scores);
  for Team := 0 to High(Levels) do
    if Eliminated[Team] > 0 then Levels[Team] := Eliminated[Team]
    else Inc(Levels[Team], Checkpoint + 1);
  Result := RankPartyScores(Levels, prmDense);
end;

function ConfiguredHoldThreshold(Beat, FirstBeat, LastBeat: integer): double;
begin
  Result := 0;
  if LastBeat > FirstBeat then
    Result := EnsureRange((Beat - FirstBeat) / (0.75 * (LastBeat - FirstBeat)), 0.0, 1.0);
end;

function ConfiguredPastHalfway(PhraseEnd, First, Last: double): boolean;
begin
  Result := (Last > First) and (PhraseEnd >= (First + Last) / 2);
end;

function TPartyTimedMute.AdvanceMute(NowMs: QWord): boolean;
begin
  Result := false;
  if MuteDeadline = 0 then
  begin
    // The original starts with one audible interval before it can mute.
    MuteDeadline := NowMs + (10 + Random(3) + Random(3)) * 1000;
    Exit;
  end;
  if NowMs < MuteDeadline then Exit;
  Muted := not Muted;
  if Muted then MuteDeadline := NowMs + (4 + Random(3)) * 1000
  else MuteDeadline := NowMs + (6 + Random(3)) * 1000;
  Result := true;
end;

procedure TConfiguredEffectTimeline.Select(Kind: TConfiguredEffect; Coverage: integer; const Phrases: TConfiguredPhrases);
var Exact: double; Count, I, J: integer; Pool: TConfiguredPhrases;
begin
  FSpans[Kind] := nil;
  if (Coverage <= 0) or (Length(Phrases) = 0) then Exit;
  Exact := Length(Phrases) * Min(Coverage, 100) / 100;
  Count := Floor(Exact);
  if (Exact > Count) and (Random < Exact - Count) then Inc(Count);
  if Count = 0 then Exit;
  Pool := Copy(Phrases);
  SetLength(FSpans[Kind], Count);
  for I := 0 to Count - 1 do
  begin
    J := I + Random(Length(Pool) - I);
    FSpans[Kind][I] := Pool[J];
    Pool[J] := Pool[I];
  end;
end;

function TConfiguredEffectTimeline.AtBeat(Beat: double): TConfiguredEffects;
var Kind: TConfiguredEffect; Phrase: TConfiguredPhrase;
begin
  Result := [];
  for Kind := Low(TConfiguredEffect) to High(TConfiguredEffect) do
    for Phrase in FSpans[Kind] do
      if (Beat >= Phrase.StartBeat) and (Beat < Phrase.EndBeat) then
      begin
        Include(Result, Kind);
        Break;
      end;
end;

function TConfiguredEffectTimeline.HiddenLyrics: TConfiguredPhrases;
begin
  Result := FSpans[ceHideLyrics];
end;

end.
