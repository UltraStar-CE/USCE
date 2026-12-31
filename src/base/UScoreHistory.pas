{* UltraStar Deluxe - Karaoke Game
 *
 * UltraStar Deluxe is the legal property of its developers, whose names
 * are too numerous to list here. Please refer to the COPYRIGHT
 * file distributed with this source distribution.
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; see the file COPYING. If not, write to
 * the Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
 * Boston, MA 02110-1301, USA.
 *
 * $URL$
 * $Id$
 *}

unit UScoreHistory;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

type
  TScoredBeat = record
    Track, Beat, SentenceIndex: integer;
    Points: real;
    Golden: boolean;
    NotePotentialConsumed, LinePotentialConsumed, LinePotentialReopened: boolean;
  end;

  TSentenceScore = record
    Points, Bonus: real;
    Finalized, EffectsShown: boolean;
  end;

  // One history per player. Seeking starts a new presentation pass, while
  // a new take replaces only the beats actually revisited.
  TScoreHistory = record
  private
    FBeats: array of TScoredBeat;
    FCount: integer;
    FLines: array of array of TSentenceScore;
    FReopenedBonus: real;
    function BeatIndex(Track, Beat: integer; CreateMissing: boolean): integer;
    procedure EnsureLine(Track, Index: integer);
  public
    procedure Clear;
    procedure ResetEffects;
    function LowerBound(Track, Beat: integer): integer;
    function BeatAt(Index: integer): TScoredBeat;
    function Hit(Track, SentenceIndex, Beat: integer): boolean;
    function Line(Track, Index: integer): TSentenceScore;
    function ReplaceBeat(Track, SentenceIndex, Beat: integer; Points: real;
      Golden: boolean; out Previous: TScoredBeat): boolean;
    function FinalizeLine(Track, Index: integer; Bonus: real; ShowEffects: boolean;
      out BonusChange: real): boolean;
    function SetBeatPotentialConsumed(Track, Beat: integer; ForLine, Consumed: boolean;
      EarnedLineBonus: real = 0): boolean;
    procedure UpdateReopenedLineBonus(Track, EndBeat: integer; BonusChange: real);
    property Count: integer read FCount;
    property ReopenedBonus: real read FReopenedBonus;
  end;

implementation

uses Math;

procedure TScoreHistory.Clear;
begin
  FBeats := nil;
  FCount := 0;
  FLines := nil;
  FReopenedBonus := 0;
end;

procedure TScoreHistory.ResetEffects;
var T, I: integer;
begin
  for T := 0 to High(FLines) do
    for I := 0 to High(FLines[T]) do
      FLines[T][I].EffectsShown := false;
end;

procedure TScoreHistory.EnsureLine(Track, Index: integer);
begin
  if Track >= Length(FLines) then SetLength(FLines, Track + 1);
  if Index >= Length(FLines[Track]) then
    SetLength(FLines[Track], Max(Index + 1, 2 * Length(FLines[Track])));
end;

function TScoreHistory.Line(Track, Index: integer): TSentenceScore;
begin
  if (Track < 0) or (Track > High(FLines)) or (Index < 0) or (Index > High(FLines[Track])) then
    Exit(Default(TSentenceScore));
  Result := FLines[Track][Index];
end;

function TScoreHistory.BeatAt(Index: integer): TScoredBeat;
begin
  Result := FBeats[Index];
end;

// Sorted by track and beat: normal playback appends, retries find the old result.
function TScoreHistory.LowerBound(Track, Beat: integer): integer;
var L, R, M: integer;
begin
  L := 0;
  R := FCount;
  while L < R do
  begin
    M := L + (R - L) div 2;
    if (FBeats[M].Track < Track) or
       ((FBeats[M].Track = Track) and (FBeats[M].Beat < Beat)) then
      L := M + 1
    else
      R := M;
  end;
  Result := L;
end;

function TScoreHistory.BeatIndex(Track, Beat: integer; CreateMissing: boolean): integer;
var L, I: integer;
begin
  L := LowerBound(Track, Beat);
  Result := L;
  if (L < FCount) and
     (FBeats[L].Track = Track) and (FBeats[L].Beat = Beat) then Exit;
  if not CreateMissing then Exit(-1);
  if FCount = Length(FBeats) then
    SetLength(FBeats, Max(64, 2 * FCount));
  for I := FCount downto L + 1 do FBeats[I] := FBeats[I - 1];
  Inc(FCount);
  FBeats[L] := Default(TScoredBeat);
  FBeats[L].Track := Track;
  FBeats[L].Beat := Beat;
end;

function TScoreHistory.Hit(Track, SentenceIndex, Beat: integer): boolean;
var I: integer;
begin
  I := BeatIndex(Track, Beat, false);
  Result := (I >= 0) and (FBeats[I].SentenceIndex = SentenceIndex) and (FBeats[I].Points > 0);
end;

function TScoreHistory.ReplaceBeat(Track, SentenceIndex, Beat: integer; Points: real;
  Golden: boolean; out Previous: TScoredBeat): boolean;
var I: integer;
begin
  I := BeatIndex(Track, Beat, true);
  Previous := FBeats[I];
  Result := (Previous.Points <> Points) or ((Points <> 0) and (Previous.Golden <> Golden));
  if not Result then Exit;
  EnsureLine(Track, SentenceIndex);
  FLines[Track][SentenceIndex].Points := FLines[Track][SentenceIndex].Points + Points - Previous.Points;
  FBeats[I].Points := Points;
  FBeats[I].Golden := Golden;
  FBeats[I].SentenceIndex := SentenceIndex;
end;

function TScoreHistory.FinalizeLine(Track, Index: integer; Bonus: real; ShowEffects: boolean;
  out BonusChange: real): boolean;
begin
  EnsureLine(Track, Index);
  // A late beat can revise the bonus silently, even after the rating was shown.
  Result := not ShowEffects or not FLines[Track][Index].EffectsShown;
  if not Result then Exit;
  if ShowEffects then FLines[Track][Index].EffectsShown := true;
  BonusChange := Bonus - FLines[Track][Index].Bonus;
  FLines[Track][Index].Bonus := Bonus;
  FLines[Track][Index].Finalized := true;
end;

procedure TScoreHistory.UpdateReopenedLineBonus(Track, EndBeat: integer; BonusChange: real);
var I: integer;
begin
  if BonusChange = 0 then Exit;
  I := BeatIndex(Track, EndBeat, false);
  if (I >= 0) and FBeats[I].LinePotentialReopened then
    FReopenedBonus := FReopenedBonus + BonusChange;
end;

function TScoreHistory.SetBeatPotentialConsumed(Track, Beat: integer; ForLine, Consumed: boolean;
  EarnedLineBonus: real): boolean;
var I: integer;
begin
  I := BeatIndex(Track, Beat, Consumed);
  if I < 0 then Exit(false);
  if ForLine then
  begin
    Result := FBeats[I].LinePotentialConsumed <> Consumed;
    if not Result then Exit;
    // While replay is pending, the bar must not count earned line bonus as future points.
    if not Consumed then
      FReopenedBonus := FReopenedBonus + EarnedLineBonus
    else if FBeats[I].LinePotentialReopened then
      FReopenedBonus := FReopenedBonus - EarnedLineBonus;
    FBeats[I].LinePotentialReopened := not Consumed;
    FBeats[I].LinePotentialConsumed := Consumed;
  end
  else
  begin
    Result := FBeats[I].NotePotentialConsumed <> Consumed;
    FBeats[I].NotePotentialConsumed := Consumed;
  end;
end;

end.
