program TestMedleySelection;

{$MODE Delphi}

uses SysUtils, UMedleySelection;

type
  TTestPool = class
    function Eligible(SongIndex: integer): boolean;
  end;

procedure Check(Condition: boolean; const MessageText: string);
begin
  if not Condition then
    raise Exception.Create(MessageText);
end;

function TTestPool.Eligible(SongIndex: integer): boolean;
begin
  Check((SongIndex = 1) or (SongIndex = 2) or (SongIndex = 4),
    'Unexpected candidate outside the explicit pool');
  Result := SongIndex <> 1;
end;

var
  Pool: TTestPool;
  Input: array[0..4] of integer = (1, 2, 2, -1, 4);
  Selected, Repeated: TMedleySongIndices;
  FirstIndex, LastIndex: integer;
begin
  Pool := TTestPool.Create;
  try
    RandSeed := 617;
    Check(DrawRandomMedley(Input, 2, true, Pool.Eligible, Selected),
      'Two eligible songs should satisfy an exact draw');
    Check((Length(Selected) = 2) and (Selected[0] + Selected[1] = 6) and
      (Selected[0] <> Selected[1]), 'Draw must contain songs 2 and 4 once each');
    FirstIndex := Selected[0];
    LastIndex := Selected[1];
    Check((Input[0] = 1) and (Input[1] = 2) and (Input[2] = 2) and
      (Input[3] = -1) and (Input[4] = 4), 'Draw must preserve the candidate pool');

    RandSeed := 617;
    Check(DrawRandomMedley(Input, 2, true, Pool.Eligible, Repeated) and
      (Repeated[0] = FirstIndex) and (Repeated[1] = LastIndex),
      'The same seed and pool must produce the same draw');
    Check(not DrawRandomMedley(Input, 3, true, Pool.Eligible, Selected) and
      (Length(Selected) = 2) and (Selected[0] = FirstIndex) and (Selected[1] = LastIndex),
      'An exact draw that falls short must preserve the previous selection');
    Check(not DrawRandomMedley([1], 1, false, Pool.Eligible, Selected),
      'A pool with no eligible song should fail');
    Check(DrawRandomMedley(Input, 3, false, Pool.Eligible, Selected) and
      (Length(Selected) = 2), 'The normal medley path should permit a shorter draw');
  finally
    Pool.Free;
  end;
  WriteLn('Medley selection tests passed');
end.
