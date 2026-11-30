program TestPartyCheer;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

uses Math, UMusic, USong, UPartyCheer;

procedure Check(Condition: Boolean; const MessageText: string);
begin
  if Condition then Exit;
  WriteLn(MessageText);
  Halt(1);
end;

procedure AddNote(var Track: TLines; First, Last: Integer; Kind: TNoteType;
  Excluded: Boolean = false);
var
  Index: Integer;
begin
  SetLength(Track.Lines, 1);
  Index := Length(Track.Lines[0].Notes);
  SetLength(Track.Lines[0].Notes, Index + 1);
  Track.Lines[0].HighNote := Index;
  with Track.Lines[0].Notes[Index] do
  begin
    StartBeat := First - 2;
    Duration := Last - First;
    NoteType := Kind;
    ScoreExcluded := Excluded;
  end;
end;

var
  Cheer: TPartyCheerScore;
  Song: TSong;
  Step: Integer;
begin
  Song := TSong.Create;
  try
    Song.BPM := 60;
    Song.Gap := 2000;
    SetLength(Song.Tracks, 3);
    AddNote(Song.Tracks[0], 2, 4, ntNormal);
    AddNote(Song.Tracks[0], 4, 12, ntNormal);
    AddNote(Song.Tracks[0], 15, 25, ntFreestyle);
    AddNote(Song.Tracks[0], 25, 30, ntNormal, true);
    AddNote(Song.Tracks[0], 100, 110, ntRap);
    AddNote(Song.Tracks[0], 124, 130, ntGolden);
    AddNote(Song.Tracks[1], 7, 15, ntGolden);
    AddNote(Song.Tracks[1], 110, 114, ntRapGolden);
    AddNote(Song.Tracks[2], 30, 100, ntNormal);

    // The playable union is [5, 15], [100, 114] and [124, 125].
    Cheer.Start(Song.Tracks, Song, [1, 0, 0, -1, 3], 5, 125, 2);
    Cheer.Advance(15, true, [4, 1], 4);
    Check(SameValue(Cheer.SingableProgress, 0.4), 'Clip and union the actual voices');
    Check((Cheer.Points(0) = 2500) and (Cheer.Points(1) = 625),
      'Award points in proportion to the eligible audience supporting each team');
    Cheer.Advance(100, true, [4, 4], 4);
    Check(Cheer.Points(1) = 625, 'Freestyle, excluded and unassigned notes and rests do not score');
    Cheer.Advance(109.99, true, [4, 1], 4);
    Check(Cheer.Points(0) < PartyCheerMaxPoints, 'Full support below 80% has not reached the cap');
    Cheer.Advance(110, true, [4, 1], 4);
    Check(SameValue(Cheer.SingableProgress, 0.8), 'Rap is part of chart progress');
    Check((Cheer.Points(0) = PartyCheerMaxPoints) and (Cheer.Points(1) = 1250),
      'Full support reaches the cap at 80% and quarter support scales to a quarter of it');
    Cheer.Advance(140, true, [9, 1], 4);
    Check(SameValue(Cheer.SingableProgress, 1.0) and
      (Cheer.Points(0) = PartyCheerMaxPoints) and (Cheer.Points(1) = 1562),
      'Stop accruing at the playable end and cap the score');

    Cheer.Start(Song.Tracks, Song, [0, 1], 5, 125, 1);
    for Step := 501 to 11000 do
      Cheer.Advance(Step / 100, true, [1], 4);
    Check((Cheer.Points(0) = 1250) and SameValue(Cheer.SingableProgress, 0.8),
      'Small playback samples and long gaps preserve normalized scoring');

    Cheer.Start(Song.Tracks, Song, [0, 1], 5, 125, 1);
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

    Cheer.Start(Song.Tracks, Song, [], 5, 125, 2);
    Cheer.Advance(125, true, [3, 3], 3);
    Check((Cheer.SingableProgress = 0) and (Cheer.Points(0) = 0) and
      (Cheer.Points(-1) = 0) and (Cheer.Points(2) = 0),
      'An empty chart clears progress and awards no points');
  finally
    Song.Free;
  end;
  WriteLn('Party cheer tests passed');
end.
