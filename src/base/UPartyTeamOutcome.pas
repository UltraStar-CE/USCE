unit UPartyTeamOutcome;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses USingScores;

type
  TPartyTeamOutcome = record
  private
    FRows: TPartyScoreRows;
  public
    procedure Reset;
    procedure Capture(Scores: TSingScores);
    property Rows: TPartyScoreRows read FRows;
  end;

implementation

uses UNote, UParty;

procedure TPartyTeamOutcome.Reset;
begin
  FRows := nil;
end;

procedure TPartyTeamOutcome.Capture(Scores: TSingScores);
var
  Team, Singer, Members, TeamVoices: integer;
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
    UseRawScores := Length(FinalRows[Team].Contributions) = 0;
    if UseRawScores then SetLength(FinalRows[Team].Contributions, TeamVoices);
    for Singer := 0 to High(Player) do
      if Singer in FinalRows[Team].Members then
      begin
        if (Singer div TeamVoices <> Team) or (Player[Singer].Track <> Party.TeamSingerTrack(Singer)) then Exit;
        if UseRawScores then
          with FinalRows[Team].Contributions[Members] do
          begin
            LabelText := Player[Singer].Name;
            Points := Player[Singer].ScoreTotalInt;
          end;
        Inc(Members);
      end;
    if Members <> TeamVoices then Exit;
  end;
  FRows := FinalRows;
end;

end.
