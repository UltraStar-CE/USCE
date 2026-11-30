program TestPartyMicHandoff;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses SysUtils, UPartyMicHandoff;

procedure Check(Condition: boolean; const Failure: string);
begin
  if not Condition then raise Exception.Create(Failure);
end;

procedure AddPhrase(var Phrases: TPartyHandoffPhrases; First, Last: double; Weight: Int64);
var Index: integer;
begin
  Index := Length(Phrases);
  SetLength(Phrases, Index + 1);
  Phrases[Index].First := First;
  Phrases[Index].Last := Last;
  Phrases[Index].Weight := Weight;
end;

var
  Handoff, Repeated: TPartyMicHandoff;
  Phrases: TPartyHandoffPhrases;
  Rosters: TPartyHandoffRosters;
  State: TPartyHandoffState;
  I, Previous, PriorChange, Turns: integer;
begin
  Rosters := TPartyHandoffRosters.Create(
    TPartyHandoffRoster.Create('Lead', 'Bel', 'Casey'),
    TPartyHandoffRoster.Create('Phone owner'));
  AddPhrase(Phrases, 1, 3, 4);
  AddPhrase(Phrases, 2, 4, 6);
  AddPhrase(Phrases, 5, 5.8, 0);
  AddPhrase(Phrases, 7, 9, 8);
  Handoff.Build(Phrases, Rosters, false);
  State := Handoff.StateAt(5.25);
  Check((State.Turn = 1) and (State.WarningEnd = 7) and (State.WarningDuration = 1.75),
    'Configured handoff skips overlaps and freestyle and warns before the next playable phrase');
  Check((Handoff.StateAt(6.999).Turn = 1) and (Handoff.StateAt(7).Turn = 2) and
    (Handoff.StateAt(6).Turn = 1), 'Turns are exact at the boundary and recover on rewind');
  Check((Handoff.Singer(0, 1) = 'Lead') and (Handoff.Singer(0, 4) = 'Lead') and
    (Handoff.Singer(1, 2) = 'Phone owner') and not Handoff.TeamCanPass(1),
    'Configured rotation follows roster order and phone owners retain their input');
  State := PartyMedleyHandoff(2, 3, 9.25, 10);
  Check((State.Turn = 2) and (State.WarningEnd = 10) and (State.WarningDuration = 1.75),
    'Medley changes at clip boundaries');
  Check((PartyMedleyHandoff(2, 3, 10, 10).WarningDuration = 0) and
    (PartyMedleyHandoff(3, 3, 9.8, 10).WarningDuration = 0), 'No expired or final-clip warning');

  Phrases := nil;
  for I := 0 to 99 do AddPhrase(Phrases, I * 3, I * 3 + 2, 1);
  RandSeed := 494;
  Handoff.Build(Phrases, Rosters, true);
  RandSeed := 494;
  Repeated.Build(Phrases, Rosters, true);
  Previous := 1;
  PriorChange := -1;
  Turns := 0;
  Check(Handoff.Singer(0, 1) = 'Lead', 'Team Duel starts with the current scheduled singer');
  for I := 1 to 99 do
  begin
    State := Handoff.StateAt(I * 3);
    Check(State.Turn = Repeated.StateAt(I * 3).Turn, 'A fixed seed reproduces the Team Duel schedule');
    if State.Turn = Previous then Continue;
    if Turns > 0 then Check((I - PriorChange >= 6) and (I - PriorChange <= 12),
      'Legacy changes are spaced by 6-12% of uniform weighted chart content');
    Check((I < 99) and (Handoff.Singer(0, Previous) <> Handoff.Singer(0, State.Turn)) and
      (Handoff.Singer(0, State.Turn) = Repeated.Singer(0, State.Turn)),
      'Choose a reproducible different singer and avoid a last-phrase handoff');
    Check((Handoff.StateAt(I * 3 - 11).WarningEnd = I * 3) and
      (Handoff.StateAt(I * 3 - 11).WarningDuration = 11),
      'Team Duel warns up to 11 seconds before the scheduled switch');
    Previous := State.Turn;
    PriorChange := I;
    Inc(Turns);
  end;
  Check(Turns > 5, 'A long chart has multiple rotating singers');
  WriteLn('Party microphone handoff tests passed');
end.
