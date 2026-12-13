unit UPartyHandoffPresenter;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses UPartyMicHandoff, USingScores, USong;

type
  TShowPartyHandoffMessage = procedure(const Caption: UTF8String;
    WarningEnd, WarningDuration: double) of object;

  TPartyHandoffPresenter = record
  private
    FPartyMicHandoff: TPartyMicHandoff;
    FLastHandoffTurn: integer;
    FLastHandoffWarningEnd: double;
  public
    procedure Prepare(Song: TSong; Mode: TSingMode);
    procedure ResetWarning;
    function Timing(Position, MedleyEnd: double; Mode: TSingMode): TPartyHandoffState;
    procedure AdvanceLegacy(Position: double; Scores: TSingScores;
      const ShowMessage: TShowPartyHandoffMessage);
  end;

implementation

uses Math, SysUtils, UGraphic, ULanguage, UMusic, UNote, UParty;

procedure TPartyHandoffPresenter.ResetWarning;
begin
  FLastHandoffWarningEnd := -Infinity;
end;

procedure TPartyHandoffPresenter.Prepare(Song: TSong; Mode: TSingMode);
var
  Rosters: TPartyHandoffRosters;
  Phrases: TPartyHandoffPhrases;
  ChartLine: TLine;
  Note: TLineFragment;
  Team, Count, FirstBeat, LastBeat, FirstNote: integer;
  Weight: Int64;
begin
  FPartyMicHandoff := Default(TPartyMicHandoff);
  FLastHandoffTurn := 0;
  ResetWarning;
  if not Party.IsPassMicRound then Exit;
  SetLength(Rosters, Length(Party.RoundTeams));
  for Team := 0 to High(Rosters) do Rosters[Team] := Party.PassMicRoster(Team);
  if (Mode <> smMedley) and (Length(Song.Tracks) > 0) then
  begin
    SetLength(Phrases, Length(Song.Tracks[0].Lines));
    Count := 0;
    for ChartLine in Song.Tracks[0].Lines do
    begin
      FirstBeat := High(integer);
      FirstNote := High(integer);
      LastBeat := Low(integer);
      Weight := 0;
      for Note in ChartLine.Notes do
      begin
        if Note.ScoreExcluded or (Note.Duration <= 0) then Continue;
        FirstNote := Min(FirstNote, Note.StartBeat);
        LastBeat := Max(LastBeat, Note.EndBeat);
        if Note.NoteType = ntFreestyle then Continue;
        FirstBeat := Min(FirstBeat, Note.StartBeat);
        Inc(Weight, Int64(Note.Duration) * Ord(Note.NoteType));
      end;
      if FirstBeat = High(integer) then FirstBeat := FirstNote;
      if FirstBeat >= LastBeat then Continue;
      Phrases[Count].First := GetTimeFromBeat(FirstBeat, Song);
      Phrases[Count].Last := GetTimeFromBeat(LastBeat, Song);
      Phrases[Count].Weight := Weight;
      Inc(Count);
    end;
    SetLength(Phrases, Count);
  end;
  FPartyMicHandoff.Build(Phrases, Rosters, Party.IsLegacyTeamDuel);
end;

function TPartyHandoffPresenter.Timing(Position, MedleyEnd: double; Mode: TSingMode): TPartyHandoffState;
begin
  if Mode = smMedley then
    Exit(PartyMedleyHandoff(PlaylistMedley.CurrentMedleySong, PlaylistMedley.NumMedleySongs, Position, MedleyEnd));
  Result := FPartyMicHandoff.StateAt(Position);
end;

procedure TPartyHandoffPresenter.AdvanceLegacy(Position: double; Scores: TSingScores;
  const ShowMessage: TShowPartyHandoffMessage);
var
  State: TPartyHandoffState;
  Rows: TPartyScoreRows;
  Team, Value: integer;
  Changed: boolean;
  Names, Caption, Singer: UTF8String;
  WarningEnd: double;
begin
  State := FPartyMicHandoff.StateAt(Position);
  WarningEnd := State.WarningEnd;
  if State.WarningDuration <= 0 then WarningEnd := -Infinity;
  if WarningEnd <> FLastHandoffWarningEnd then
  begin
    FLastHandoffWarningEnd := WarningEnd;
    Names := '';
    Caption := '';
    if State.WarningDuration > 0 then
      for Team := 0 to High(Party.RoundTeams) do
        if FPartyMicHandoff.TeamCanPass(Team) then
        begin
          if Names <> '' then Names := Names + ' / ';
          Names := Names + FPartyMicHandoff.Singer(Team, State.Turn + 1);
        end;
    if Names <> '' then
    begin
      Caption := StringReplace(Language.Translate('PARTY_PASS_MIC_NEXT'), '{names}', Names, []);
      if Length(Caption) > 180 then Caption := Language.Translate('PARTY_PASS_MIC_SOON');
    end;
    ShowMessage(Caption, State.WarningEnd, State.WarningDuration);
  end;

  if Length(Player) <> Length(Party.RoundTeams) then Exit;
  Rows := Copy(Scores.CurrentTeamRows);
  Changed := (State.Turn <> FLastHandoffTurn) or (Length(Rows) <> Length(Player));
  FLastHandoffTurn := State.Turn;
  SetLength(Rows, Length(Player));
  for Team := 0 to High(Rows) do
  begin
    Value := Player[Team].ScoreTotalInt;
    if Changed then
    begin
      Rows[Team].Members := [Team];
      Singer := FPartyMicHandoff.Singer(Team, State.Turn);
      ScreenSing.PlayerNames[Team + 1] := Singer;
      ScreenSing.PlayerDuetNames[Team + 1] := Singer;
      Rows[Team].Caption := Party.RoundTeams[Team].Name + ' / ' + Singer;
    end;
    if Rows[Team].Value <> Value then Changed := true;
    Rows[Team].Value := Value;
    Rows[Team].Maximum := 10000;
  end;
  if Changed then Scores.SetPartyRows(Rows);
end;

end.
