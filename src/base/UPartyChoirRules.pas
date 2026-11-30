// SPDX-License-Identifier: GPL-2.0-or-later
unit UPartyChoirRules;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

type
  TPartyCuePhase = (pcpNone, pcpReady, pcpSing);
  TPartyCueRandom = function: double;
  TPartyPitchWindow = record
    First, Last: double;
    Tone: integer;
  end;
  TPartyPitchWindows = array of TPartyPitchWindow;
  TPartyCueLine = record
    First, Last: double;
    Lyric: UTF8String;
    Scored, Golden: boolean;
    Notes: TPartyPitchWindows;
  end;
  TPartyCueChart = array of TPartyCueLine;
  TPartyPhraseCue = record
    First, Last, Warning: double;
    Line: integer; // zero-based chart line
  end;
  TPartyPhraseCues = array of TPartyPhraseCue;
  TPartyChoirSample = record
    Time, PhraseStart: double;
    Tone: integer;
  end;
  TPartyChoirSamples = array of TPartyChoirSample;
  TPartyChoirCredit = record
    Phones, Samples, Settled, Hits: integer;
    Valid: boolean;
    procedure Start(PhoneCount, SampleCount: integer);
    function Settle(Sample, MatchingPhones: integer): boolean;
    function Points: integer;
  end;
  TPartySharedScores = array of double;

function PlanPartyPhrases(const Chart: TPartyCueChart; const Draw: TPartyCueRandom;
  Shared, RequirePitch: boolean): TPartyPhraseCues;
function BuildPartyChoirSamples(const Chart: TPartyCueChart;
  const Cues: TPartyPhraseCues): TPartyChoirSamples;
function PartyCueAt(const Cues: TPartyPhraseCues; Position: double): TPartyCuePhase;
function ChoirCaptureMatches(Floor, Rms, Pitch, Tone: integer): boolean;
function SettlePartySharedPhrase(var Totals: TPartySharedScores; Voices: integer;
  Shared: boolean; const LaneScores: array of double): boolean;

implementation

uses Classes, Math;

const
  CueLead = 1.75;
  SampleInterval = 0.25;
  SampleMargin = 0.05;
  ChoirCap = 500;

type
  TEligibleCue = record
    Cue: TPartyPhraseCue;
    KeyIndex, Occurrence, Priority: integer;
    Golden: boolean;
    Pick: double;
  end;
  TEligibleCues = array of TEligibleCue;

function LyricKey(const Lyric: UTF8String): UTF8String;
var
  C: char;
  I, Count: integer;
begin
  SetLength(Result, Length(Lyric));
  Count := 0;
  for I := 1 to Length(Lyric) do
  begin
    C := Lyric[I];
    case C of
      #9..#13, ' '..'/', ':'..'@', '['..'`', '{'..'~': Continue;
      'A'..'Z': C := Chr(Ord(C) + 32);
    end;
    Inc(Count);
    Result[Count] := C;
  end;
  SetLength(Result, Count);
end;

function HasPitch(const Line: TPartyCueLine): boolean;
var
  Note: TPartyPitchWindow;
begin
  for Note in Line.Notes do
    if Min(Line.Last, Note.Last) - Max(Line.First, Note.First) >= 2 * SampleMargin then Exit(true);
  Result := false;
end;

procedure SortEligible(var Items: TEligibleCues; Left, Right: integer);
var
  I, J: integer;
  Pivot, Temp: TEligibleCue;
  function Before(const A, B: TEligibleCue): boolean;
  begin
    if A.Priority <> B.Priority then Exit(A.Priority > B.Priority);
    if A.Pick <> B.Pick then Exit(A.Pick < B.Pick);
    Result := A.Cue.Line < B.Cue.Line;
  end;
begin
  I := Left;
  J := Right;
  Pivot := Items[Left + (Right - Left) div 2];
  repeat
    while Before(Items[I], Pivot) do Inc(I);
    while Before(Pivot, Items[J]) do Dec(J);
    if I <= J then
    begin
      Temp := Items[I];
      Items[I] := Items[J];
      Items[J] := Temp;
      Inc(I);
      Dec(J);
    end;
  until I > J;
  if Left < J then SortEligible(Items, Left, J);
  if I < Right then SortEligible(Items, I, Right);
end;

function PlanPartyPhrases(const Chart: TPartyCueChart; const Draw: TPartyCueRandom;
  Shared, RequirePitch: boolean): TPartyPhraseCues;
var
  Eligible: TEligibleCues;
  Keys: TStringList;
  Counts: array of integer;
  Item: TEligibleCue;
  Cue: TPartyPhraseCue;
  Key: UTF8String;
  I, J, Count, IdIndex, MaxCues, Position: integer;
  Overlaps: boolean;
begin
  Result := nil;
  Count := 0;
  SetLength(Eligible, Length(Chart));
  Keys := TStringList.Create;
  try
    Keys.CaseSensitive := true;
    for I := 0 to High(Chart) do
    begin
      if not Chart[I].Scored or (Chart[I].First >= Chart[I].Last) or
         (RequirePitch and not HasPitch(Chart[I])) then Continue;
      Key := LyricKey(Chart[I].Lyric);
      if Shared and (Key = '') then Continue;
      IdIndex := Keys.IndexOf(Key);
      if IdIndex < 0 then
      begin
        IdIndex := Keys.Add(Key);
        SetLength(Counts, Keys.Count);
      end;
      Inc(Counts[IdIndex]);
      with Eligible[Count] do
      begin
        Cue.First := Chart[I].First;
        Cue.Last := Chart[I].Last;
        Cue.Warning := Cue.First - CueLead;
        Cue.Line := I;
        Occurrence := Counts[IdIndex];
        KeyIndex := IdIndex;
        Golden := Chart[I].Golden;
      end;
      Inc(Count);
    end;
    if Count = 0 then Exit;
    SetLength(Eligible, Count);
    MaxCues := Max(1, Floor(Count * (0.05 + Draw() * 0.05) + 0.5));
    for I := 0 to High(Eligible) do
      with Eligible[I] do
      begin
        if (Keys[KeyIndex] <> '') and (Counts[KeyIndex] > 1) then
          Priority := 2 + Ord((Occurrence > 1) and not Shared)
        else Priority := Ord(Golden);
        Pick := Draw();
      end;
  finally
    Keys.Free;
  end;

  if Count > 1 then SortEligible(Eligible, 0, High(Eligible));
  if Shared and (Eligible[0].Priority > 0) then MaxCues := Count;
  SetLength(Result, MaxCues);
  Count := 0;
  for Item in Eligible do
  begin
    if Shared and (Item.Priority < Eligible[0].Priority) then Break;
    Cue := Item.Cue;
    Overlaps := false;
    for J := 0 to Count - 1 do
      if (Cue.Warning < Result[J].Last) and (Cue.Last > Result[J].Warning) then
      begin
        Overlaps := true;
        Break;
      end;
    if Overlaps then Continue;
    Position := Count;
    while (Position > 0) and (Result[Position - 1].Warning > Cue.Warning) do
    begin
      Result[Position] := Result[Position - 1];
      Dec(Position);
    end;
    Result[Position] := Cue;
    Inc(Count);
    if Count = MaxCues then Break;
  end;
  SetLength(Result, Count);
end;

function BuildPartyChoirSamples(const Chart: TPartyCueChart;
  const Cues: TPartyPhraseCues): TPartyChoirSamples;
var
  Cue: TPartyPhraseCue;
  Note: TPartyPitchWindow;
  Sample: TPartyChoirSample;
  First, Last: double;
  I, Count, At, Position: integer;
begin
  Result := nil;
  for Cue in Cues do
    for Note in Chart[Cue.Line].Notes do
    begin
      First := Max(Cue.First, Note.First);
      Last := Min(Cue.Last, Note.Last);
      if Last - First < 2 * SampleMargin then Continue;
      Count := Max(1, Floor((Last - First) / SampleInterval));
      At := Length(Result);
      SetLength(Result, At + Count);
      for I := 0 to Count - 1 do
      begin
        Sample.Time := First + (I + 0.5) * (Last - First) / Count;
        Sample.Tone := Note.Tone;
        Sample.PhraseStart := Cue.First;
        Position := At + I;
        while (Position > 0) and (Result[Position - 1].Time > Sample.Time) do
        begin
          Result[Position] := Result[Position - 1];
          Dec(Position);
        end;
        Result[Position] := Sample;
      end;
    end;
end;

function PartyCueAt(const Cues: TPartyPhraseCues; Position: double): TPartyCuePhase;
var
  Left, Right, Mid: integer;
begin
  Left := 0;
  Right := Length(Cues);
  while Left < Right do
  begin
    Mid := Left + (Right - Left) div 2;
    if Cues[Mid].Warning <= Position then Left := Mid + 1 else Right := Mid;
  end;
  Result := pcpNone;
  if (Left = 0) or (Position >= Cues[Left - 1].Last) then Exit;
  if Position >= Cues[Left - 1].First then Result := pcpSing else Result := pcpReady;
end;

function ChoirCaptureMatches(Floor, Rms, Pitch, Tone: integer): boolean;
begin
  Result := (Floor >= 0) and (Pitch = ((Tone mod 12 + 12) mod 12)) and
    (Rms >= Max(96, Floor * 2.5));
end;

procedure TPartyChoirCredit.Start(PhoneCount, SampleCount: integer);
begin
  Self := Default(TPartyChoirCredit);
  Phones := PhoneCount;
  Samples := SampleCount;
  Valid := (Phones > 0) and (Samples > 0);
end;

function TPartyChoirCredit.Settle(Sample, MatchingPhones: integer): boolean;
begin
  Result := Valid and (Sample = Settled) and (Sample < Samples);
  if not Result then Exit;
  Inc(Settled);
  Inc(Hits, EnsureRange(MatchingPhones, 0, Phones));
end;

function TPartyChoirCredit.Points: integer;
begin
  if not Valid then Exit(0);
  Result := (Int64(ChoirCap) * Hits) div (Int64(Phones) * Samples);
end;

function SettlePartySharedPhrase(var Totals: TPartySharedScores; Voices: integer;
  Shared: boolean; const LaneScores: array of double): boolean;
var
  Team, Voice, Count: integer;
  Points: double;
  Earned: TPartySharedScores;
begin
  Result := false;
  if (Voices < 1) or (Length(LaneScores) <> Length(Totals) * Voices) then Exit;
  Count := 1;
  if Shared then Count := Voices;
  SetLength(Earned, Length(Totals));
  for Team := 0 to High(Totals) do
  begin
    Points := 0;
    for Voice := 0 to Count - 1 do
    begin
      if LaneScores[Team * Voices + Voice] < 0 then Exit;
      Points := Points + LaneScores[Team * Voices + Voice];
    end;
    Earned[Team] := Points / Count;
  end;
  for Team := 0 to High(Totals) do Totals[Team] := Totals[Team] + Earned[Team];
  Result := true;
end;

end.
