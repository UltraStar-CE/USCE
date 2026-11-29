unit UMedleySelection;

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

interface

type
  TMedleySongIndices = array of integer;
  TMedleySongEligible = function(SongIndex: integer): boolean of object;

// Draw only from Candidates. An exact draw that falls short leaves Selected unchanged.
function DrawRandomMedley(const Candidates: array of integer; Requested: integer;
  RequireExact: boolean; IsEligible: TMedleySongEligible;
  var Selected: TMedleySongIndices): boolean;

implementation

function DrawRandomMedley(const Candidates: array of integer; Requested: integer;
  RequireExact: boolean; IsEligible: TMedleySongEligible;
  var Selected: TMedleySongIndices): boolean;
var
  Remaining, Drawn: TMedleySongIndices;
  I, Pick, SongIndex, DrawnCount: integer;
  AlreadyDrawn: boolean;
begin
  Result := false;
  if (Requested <= 0) or not Assigned(IsEligible) then Exit;
  if RequireExact and (Requested > Length(Candidates)) then Exit;

  SetLength(Remaining, Length(Candidates));
  for I := 0 to High(Candidates) do
    Remaining[I] := Candidates[I];

  Drawn := nil;
  DrawnCount := 0;
  while (DrawnCount < Requested) and (Length(Remaining) > 0) do
  begin
    Pick := Random(Length(Remaining));
    SongIndex := Remaining[Pick];
    Remaining[Pick] := Remaining[High(Remaining)];
    SetLength(Remaining, Length(Remaining) - 1);
    if SongIndex < 0 then Continue;

    AlreadyDrawn := false;
    for I := 0 to High(Drawn) do
      if Drawn[I] = SongIndex then
      begin
        AlreadyDrawn := true;
        Break;
      end;
    if AlreadyDrawn or not IsEligible(SongIndex) then Continue;

    Inc(DrawnCount);
    SetLength(Drawn, DrawnCount);
    Drawn[DrawnCount - 1] := SongIndex;
  end;

  if (DrawnCount = 0) or (RequireExact and (DrawnCount <> Requested)) then Exit;
  Selected := Drawn;
  Result := true;
end;

end.
