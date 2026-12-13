program TestPartyOptions;

{$MODE Delphi}

uses SysUtils, UPartyOptions;

procedure Check(Condition: boolean; const MessageText: string);
begin
  if not Condition then raise Exception.Create(MessageText);
end;

var
  Options: TPartyModeOptions;
  Settings: TPartyOptionValues;
  I: integer;
  SawMedley, SawDuet, SawSurvival, SawShared, SawHandicap: boolean;
begin
  SetLength(Options, 3);
  Options[0].Key := 'min';
  Options[0].MaximumKey := 'max';
  Options[0].Values := [0, 3000, 6000, 10000];
  Options[0].DefaultValue := 0;
  Options[1].Key := 'max';
  Options[1].Values := [10000, 2000, 7000, 5000];
  Options[1].DefaultValue := 5000;
  Options[2].Key := 'songs';
  Options[2].Values := [2, 3];
  Options[2].DefaultValue := 2;
  Check(PartyOptionsValid(Options), 'Disjoint options and range are valid');

  Settings := ResolvePartyOptions(Options, [3000, 2000, 3]);
  Check((Settings[0] = 0) and (Settings[1] = 5000) and (Settings[2] = 3),
    'An invalid saved range must reset only its two endpoints');
  Check(SetPartyOptionValue(Options, Settings, 0, 6000) and
    (Settings[0] = 6000) and (Settings[1] = 7000),
    'Raising the minimum should find the closest greater maximum');
  Check(SetPartyOptionValue(Options, Settings, 1, 5000) and
    (Settings[0] = 3000) and (Settings[1] = 5000),
    'Lowering the maximum should find the closest lesser minimum');
  Check(SetPartyOptionValue(Options, Settings, 0, 10000) and
    (Settings[0] = 10000) and (Settings[1] = 10000),
    'Full should be a legal equal endpoint pair');
  Check(not SetPartyOptionValue(Options, Settings, 1, 6000) and
    (Settings[0] = 10000) and (Settings[1] = 10000),
    'An unsupported value must not mutate the range');

  Options[1].Values := [2000, 5000];
  Settings := ResolvePartyOptions(Options, nil);
  Check(not SetPartyOptionValue(Options, Settings, 0, 6000) and
    (Settings[0] = 0) and (Settings[1] = 5000),
    'An impossible endpoint must not mutate the range');
  Options[2].MaximumKey := 'max';
  Check(not PartyOptionsValid(Options), 'Overlapping ranges must be rejected');
  Options[2].MaximumKey := '';
  Options[0].MaximumKey := 'unknown';
  Check(not PartyOptionsValid(Options), 'Missing endpoint keys must be rejected');
  SetLength(Options, 4);
  Options[0].Key := 'pass_medley';
  Options[1].Key := 'team_voices';
  Options[2].Key := 'perfect_lines';
  Options[3].Key := 'cues';
  SawMedley := false;
  SawDuet := false;
  SawSurvival := false;
  RandSeed := 411;
  for I := 1 to 100 do
  begin
    Settings := [2, 2, 1, 3];
    DrawCompatibleSingingOptions(Options, Settings, 2, true);
    Check(Ord(Settings[0] > 0) + Ord(Settings[1] > 1) + Ord(Settings[2] > 0) = 1,
      'Draw one of the incompatible rules');
    Check(Settings[3] = 3, 'Keep independent hidden cues');
    SawMedley := SawMedley or (Settings[0] = 2);
    SawDuet := SawDuet or (Settings[1] = 2);
    SawSurvival := SawSurvival or (Settings[2] = 1);
  end;
  Check(SawMedley and SawDuet and SawSurvival, 'Every enabled rule can be drawn');
  Settings := [2, 2, 1, 3];
  DrawCompatibleSingingOptions(Options, Settings, 1, false);
  Check((Settings[0] = 0) and (Settings[1] = 1) and (Settings[2] = 1) and
    (Settings[3] = 3), 'Remove rules the current roster cannot perform before drawing');

  SetLength(Options, 8);
  Options[4].Key := 'shared_lines';
  Options[5].Key := 'handicap';
  Options[6].Key := 'short_song';
  Options[7].Key := 'hold_the_line';
  SawShared := false;
  SawHandicap := false;
  RandSeed := 196;
  for I := 1 to 100 do
  begin
    Settings := [0, 2, 1, 3, 1, 1, 1, 1];
    DrawCompatibleSingingOptions(Options, Settings, 2, true);
    if Settings[4] <> 0 then
      Check((Settings[1] = 1) and (Settings[2] = 0) and (Settings[5] = 0) and (Settings[7] = 0),
        'A shared-lines round needs one voice and no handicap or survival')
    else
      Check((Settings[5] = 1) and ((Settings[1] > 1) <> (Settings[2] <> 0)),
        'Preserve compatible rules when another mode is drawn');
    Check((Settings[3] = 3) and (Settings[6] = 1),
      'Keep independent hidden cues and short-song rules');
    SawShared := SawShared or (Settings[4] = 1);
    SawHandicap := SawHandicap or (Settings[5] = 1);
  end;
  Check(SawShared and SawHandicap, 'Shared lines and handicap can both be drawn from the same pool');
  WriteLn('Party option tests passed');
end.
