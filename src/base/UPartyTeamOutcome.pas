unit UPartyTeamOutcome;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses UIni, USingScores;

type
  TPartyTeamOutcome = record
  private
    FRows: TPartyScoreRows;
    FNames: array[0..IMaxPlayerCount - 1] of UTF8String;
    FRawScores: array[0..IMaxPlayerCount - 1] of integer;
    FSavePending: boolean;
  public
    procedure Reset;
    procedure Capture(Scores: TSingScores; AllowSpeedHighscores: boolean);
    function AutoSave: boolean;
    function DecideSave(Allowed: boolean): boolean;
    property Rows: TPartyScoreRows read FRows;
    property SavePending: boolean read FSavePending;
  end;

implementation

uses Math, UDataBase, UNote, UParty, UPartyAudience;

procedure TPartyTeamOutcome.Reset;
begin
  FRows := nil;
  FSavePending := false;
end;

function TPartyTeamOutcome.AutoSave: boolean;
begin
  Result := FSavePending and (Party.TeamHighscorePolicy = 0);
end;

procedure TPartyTeamOutcome.Capture(Scores: TSingScores; AllowSpeedHighscores: boolean);
var
  Team, Singer, Members, TeamVoices, RawTotal: integer;
  Row: TPartyScoreRow;
  FinalRows: TPartyScoreRows;
  UseRawScores: boolean;
begin
  TeamVoices := Party.TeamVoiceCount;
  if not Party.bPartyGame or (TeamVoices < 2) then Exit;
  // Refresh the score rows after the last delayed notes and settled lines.
  Party.CallOnSing;
  FinalRows := Copy(Scores.CurrentTeamRows);
  if (Length(FinalRows) = 0) or (Length(FinalRows) <> Length(Party.Teams)) then Exit;
  if Length(Player) <> Length(FinalRows) * TeamVoices then Exit;
  for Team := 0 to High(FinalRows) do
  begin
    Members := 0;
    RawTotal := 0;
    UseRawScores := Length(FinalRows[Team].Contributions) = 0;
    if UseRawScores then SetLength(FinalRows[Team].Contributions, TeamVoices);
    for Singer := 0 to High(Player) do
      if Singer in FinalRows[Team].Members then
      begin
        if (Singer div TeamVoices <> Team) or (Player[Singer].Track <> Party.TeamSingerTrack(Singer)) then Exit;
        FNames[Singer] := Player[Singer].Name;
        Inc(RawTotal, Player[Singer].ScoreTotalInt);
        if UseRawScores then
          with FinalRows[Team].Contributions[Members] do
          begin
            LabelText := FNames[Singer];
            Points := Player[Singer].ScoreTotalInt;
          end;
        Inc(Members);
      end;
    if Members <> TeamVoices then Exit;
    FRawScores[Team] := RawTotal div TeamVoices;
  end;
  FRows := FinalRows;
  // Shared-line and choir team totals are specific to this round.
  if Party.HasSharedLines or not AllowSpeedHighscores or
     (AudienceRoundKind = pakChallenge) then Exit;
  for Row in FinalRows do
    if Row.HasChoirBonus then Exit;
  FSavePending := Party.TeamHighscorePolicy <> 2;
end;

function TPartyTeamOutcome.DecideSave(Allowed: boolean): boolean;
var
  Entries: TTeamScoreEntries;
  Team, Singer: integer;
begin
  Result := true;
  if not FSavePending then Exit;
  FSavePending := false;
  if not Allowed then Exit;
  SetLength(Entries, Length(FRows));
  for Team := 0 to High(FRows) do
  begin
    Entries[Team].Score := FRawScores[Team];
    Entries[Team].Level := High(integer);
    for Singer := 0 to High(Player) do
      if Singer in FRows[Team].Members then
      begin
        if Entries[Team].Name <> '' then Entries[Team].Name := Entries[Team].Name + ' & ';
        Entries[Team].Name := Entries[Team].Name + FNames[Singer];
        // The existing table has only one difficulty. A mixed team is listed
        // at its least demanding difficulty, so it can't outrank harder entries.
        Entries[Team].Level := Min(Entries[Team].Level, Player[Singer].Level);
        Entries[Team].TrackMask := Entries[Team].TrackMask or (1 shl Player[Singer].Track);
      end;
  end;
  Result := DataBase.SaveTeamScores(CurrentSong, Entries);
end;

end.
