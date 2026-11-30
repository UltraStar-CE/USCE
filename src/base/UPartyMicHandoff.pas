// SPDX-License-Identifier: GPL-2.0-or-later
// The Team Duel cadence follows the UltraStar Deluxe Team Duel plugin by the USDX Team.
unit UPartyMicHandoff;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

type
  TPartyHandoffPhrase = record
    First, Last: double;
    Weight: Int64;
  end;
  TPartyHandoffPhrases = array of TPartyHandoffPhrase;
  TPartyHandoffRoster = array of UTF8String;
  TPartyHandoffRosters = array of TPartyHandoffRoster;

  TPartyHandoffState = record
    Turn: integer;
    WarningEnd, WarningDuration: double;
  end;

  TPartyMicHandoff = record
  private
    FStarts: array of double;
    FNames: TPartyHandoffRosters;
    FOwners: array of array of integer;
    FWarningSeconds: double;
  public
    procedure Build(const Phrases: TPartyHandoffPhrases; const Rosters: TPartyHandoffRosters;
      Legacy: boolean);
    function StateAt(Position: double): TPartyHandoffState;
    function Singer(Team, Turn: integer): UTF8String;
    function TeamCanPass(Team: integer): boolean;
  end;

function PartyMedleyHandoff(Clip, Clips: integer; Position, ClipEnd: double): TPartyHandoffState;

implementation

uses Math;

const
  PhraseWarningSeconds = 1.75;
  LegacyWarningSeconds = 11.0;

procedure TPartyMicHandoff.Build(const Phrases: TPartyHandoffPhrases;
  const Rosters: TPartyHandoffRosters; Legacy: boolean);
var
  Phrase: TPartyHandoffPhrase;
  I, Team, Turn, Offset, PreviousOwner: integer;
  Total, Position, NextChange: Int64;
  PreviousEnd: double;
  FreestyleOnly, Take: boolean;

  function Step: Int64;
  begin
    Result := Ceil((0.06 + 0.06 * Random) * Total);
  end;

begin
  FStarts := nil;
  FOwners := nil;
  FNames := Rosters;
  FWarningSeconds := PhraseWarningSeconds;
  if Legacy then FWarningSeconds := LegacyWarningSeconds;
  Total := 0;
  if Legacy then
    for Phrase in Phrases do Inc(Total, Phrase.Weight);
  FreestyleOnly := Legacy and (Total = 0);
  if FreestyleOnly then Total := Length(Phrases);
  NextChange := 0;
  if Legacy and (Total > 0) then NextChange := Step;
  Position := 0;
  Turn := 0;
  PreviousEnd := -Infinity;
  SetLength(FStarts, Length(Phrases));
  for I := 0 to High(Phrases) do
  begin
    Phrase := Phrases[I];
    if (Phrase.Weight = 0) and not FreestyleOnly then Continue;
    Inc(Position, Phrase.Weight + Ord(FreestyleOnly));
    Take := (Turn = 0) or
      ((Phrase.First >= PreviousEnd) and
       (not Legacy or ((Position >= NextChange) and (I < High(Phrases)))));
    if Take then
    begin
      FStarts[Turn] := Phrase.First;
      Inc(Turn);
      if Legacy and (Turn > 1) then Inc(NextChange, Step);
    end;
    PreviousEnd := Max(PreviousEnd, Phrase.Last);
  end;
  SetLength(FStarts, Turn);
  if not Legacy then Exit;

  SetLength(FOwners, Length(Rosters));
  for Team := 0 to High(Rosters) do
  begin
    if Length(Rosters[Team]) <= 1 then Continue;
    SetLength(FOwners[Team], Turn);
    PreviousOwner := 0;
    for I := 1 to Turn - 1 do
    begin
      Offset := 1 + Random(Length(Rosters[Team]) - 1);
      PreviousOwner := (PreviousOwner + Offset) mod Length(Rosters[Team]);
      FOwners[Team][I] := PreviousOwner;
    end;
  end;
end;

function TPartyMicHandoff.StateAt(Position: double): TPartyHandoffState;
var
  Left, Right, Mid: integer;
begin
  Result := Default(TPartyHandoffState);
  Result.Turn := 1;
  Left := 0;
  Right := Length(FStarts);
  while Left < Right do
  begin
    Mid := Left + (Right - Left) div 2;
    if FStarts[Mid] <= Position then Left := Mid + 1
    else Right := Mid;
  end;
  if Left > 0 then Result.Turn := Left;
  if (Left < 1) or (Left >= Length(FStarts)) or
     (Position < FStarts[Left] - FWarningSeconds) then Exit;
  Result.WarningEnd := FStarts[Left];
  Result.WarningDuration := Min(FWarningSeconds, FStarts[Left] - FStarts[Left - 1]);
end;

function TPartyMicHandoff.Singer(Team, Turn: integer): UTF8String;
var
  Owner: integer;
begin
  Result := '';
  if (Team < 0) or (Team > High(FNames)) or (Length(FNames[Team]) = 0) then Exit;
  Turn := Max(1, Turn) - 1;
  if (Team <= High(FOwners)) and (Turn <= High(FOwners[Team])) then Owner := FOwners[Team][Turn]
  else Owner := Turn mod Length(FNames[Team]);
  Result := FNames[Team][Owner];
end;

function TPartyMicHandoff.TeamCanPass(Team: integer): boolean;
begin
  Result := (Team >= 0) and (Team <= High(FNames)) and (Length(FNames[Team]) > 1);
end;

function PartyMedleyHandoff(Clip, Clips: integer; Position, ClipEnd: double): TPartyHandoffState;
begin
  Result := Default(TPartyHandoffState);
  Result.Turn := Clip;
  if (Clip < Clips) and (Position < ClipEnd) and (ClipEnd - Position <= PhraseWarningSeconds) then
  begin
    Result.WarningEnd := ClipEnd;
    Result.WarningDuration := PhraseWarningSeconds;
  end;
end;

end.
