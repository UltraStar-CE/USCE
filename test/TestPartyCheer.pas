program TestPartyCheer;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses Math, fpjson, UPartyCheer, UPartyAudienceInput;

procedure Check(Condition: Boolean; const MessageText: string);
begin
  if Condition then Exit;
  WriteLn(MessageText);
  Halt(1);
end;

procedure CheckReactionBursts;
var
  Times: TCheerBursts;
  Events: TJSONArray;
begin
  Times := nil;
  Events := TJSONArray.Create;
  try
    Events.Add(TJSONObject.Create(['target', 2, 'reaction', 'heart', 'count', 1]));
    Events.Add(TJSONObject.Create(['target', 0, 'reaction', 'thumb', 'count', 0]));
    CaptureCheerBursts(Events, 2, 100, Times);
    Check(Length(Times) = 0, 'Invalid events must not hide the text fallback');
    Events.Add(TJSONObject.Create(['target', 1, 'reaction', 'heart', 'count', 3]));
    Events.Add(TJSONObject.Create(['target', 1, 'reaction', 'clap', 'count', 1]));
    CaptureCheerBursts(Events, 2, 200, Times);
    Events.Clear;
    Events.Add(TJSONObject.Create(['target', 1, 'reaction', 'heart', 'count', 1]));
    CaptureCheerBursts(Events, 2, 300, Times);
    Check((Times[0][rkHeart] = 0) and (Times[1][rkHeart] = 300) and
      (Times[1][rkClap] = 200), 'Repeated taps refresh only the matching player and symbol');
  finally
    Events.Free;
  end;
end;

procedure CheckAudienceCounts;
var
  Packet: TJSONObject;
  Values: TJSONArray;
  Counts: TAudienceCounts;
begin
  Packet := TJSONObject.Create;
  try
    Check(not ReadAudienceCounts(Packet, 2, Counts), 'Missing counts');
    Packet.Add('counts', 'invalid');
    Check(not ReadAudienceCounts(Packet, 2, Counts), 'Wrong counts type');
    Packet.Clear;
    Values := TJSONArray.Create([1]);
    Packet.Add('counts', Values);
    Check(not ReadAudienceCounts(Packet, 2, Counts), 'Incomplete tally');
    Values.Add('2');
    Check(not ReadAudienceCounts(Packet, 2, Counts), 'String count');
    Values.Delete(1);
    Values.Add(Int64(High(integer)) + 1);
    Check(not ReadAudienceCounts(Packet, 2, Counts), 'Oversized count');
    Values.Delete(1);
    Values.Add(1.5);
    Check(not ReadAudienceCounts(Packet, 2, Counts), 'Fractional count');
    Values.Delete(1);
    Values.Add(0);
    Check(ReadAudienceCounts(Packet, 2, Counts) and (Counts[0] = 1) and
      (Counts[1] = 0), 'Valid tally after malformed snapshots');
  finally
    Packet.Free;
  end;
end;

const
  Notes: array[0..5] of TPartyCheerSpan = (
    (First: 7; Last: 15), (First: 2; Last: 4), (First: 4; Last: 12),
    (First: 100; Last: 110), (First: 124; Last: 130), (First: 110; Last: 114));

var
  Cheer: TPartyCheerScore;
  Step: Integer;
begin
  CheckAudienceCounts;
  CheckReactionBursts;
  // The playable union is [5, 15], [100, 114] and [124, 125].
  Cheer.Start(Notes, 5, 125, 2);
  Cheer.Advance(15, true, [4, 1], 4);
  Check(SameValue(Cheer.SingableProgress, 0.4), 'Clip and union the scored note intervals');
  Check((Cheer.Points(0) = 2500) and (Cheer.Points(1) = 625),
    'Award points in proportion to the eligible audience supporting each team');
  Cheer.Advance(100, true, [4, 4], 4);
  Check(Cheer.Points(1) = 625, 'Gaps outside the scored note intervals do not score');
  Cheer.Advance(109.99, true, [4, 1], 4);
  Check(Cheer.Points(0) < PartyCheerMaxPoints, 'Full support below 80% has not reached the cap');
  Cheer.Advance(110, true, [4, 1], 4);
  Check(SameValue(Cheer.SingableProgress, 0.8), 'Count only elapsed time inside scored note intervals');
  Check((Cheer.Points(0) = PartyCheerMaxPoints) and (Cheer.Points(1) = 1250),
    'Full support reaches the cap at 80% and quarter support scales to a quarter of it');
  Cheer.Advance(140, true, [9, 1], 4);
  Check(SameValue(Cheer.SingableProgress, 1.0) and
    (Cheer.Points(0) = PartyCheerMaxPoints) and (Cheer.Points(1) = 1562),
    'Stop accruing at the playable end and cap the score');

  Cheer.Start(Notes, 5, 125, 1);
  for Step := 501 to 11000 do
    Cheer.Advance(Step / 100, true, [1], 4);
  Check((Cheer.Points(0) = 1250) and SameValue(Cheer.SingableProgress, 0.8),
    'Small playback samples and long gaps preserve normalized scoring');

  Cheer.Start(Notes, 5, 125, 1);
  Cheer.Advance(8, true, [], 0);
  Cheer.Advance(8, true, [3], 3);
  Cheer.Advance(10, false, [3], 3);
  Check(Cheer.Points(0) = 0, 'A stationary or paused audience cannot bank points');
  Cheer.Advance(12, true, [3], 3);
  Check(Cheer.Points(0) = 500, 'Resume accrues only the new sung time');
  Cheer.Seek(110);
  Cheer.Advance(112, true, [3], 3);
  Check(Cheer.Points(0) = 1000, 'A forward seek grants no credit for the skipped chart');
  Cheer.Seek(5);
  Cheer.Advance(112, true, [3], 3);
  Check((Cheer.Points(0) = 4750) and SameValue(Cheer.SingableProgress, 0.88),
    'After a rewind only previously unplayed chart time can score');
  Cheer.Advance(5, true, [3], 3);
  Cheer.Advance(112, true, [3], 3);
  Check(Cheer.Points(0) = 4750, 'A backward clock jump also cannot replay scoring');

  Cheer.Start(Notes, 5, 125, 1);
  Check((Cheer.Points(0) = 0) and (Cheer.SingableProgress = 0),
    'Restart clears support and played intervals');
  Cheer.Advance(15, true, [1], 1);
  Check(Cheer.Points(0) = 2500, 'Restart can score the same opening again');

  Cheer.Start([], 5, 125, 2);
  Cheer.Advance(125, true, [3, 3], 3);
  Check((Cheer.SingableProgress = 0) and (Cheer.Points(0) = 0) and
    (Cheer.Points(-1) = 0) and (Cheer.Points(2) = 0),
    'An empty chart clears progress and awards no points');
  WriteLn('Party cheer tests passed');
end.
