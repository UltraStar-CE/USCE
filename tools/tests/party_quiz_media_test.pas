program PartyQuizMediaTest;

{$MODE Delphi}{$H+}{$codepage utf8}

uses
  SysUtils, UMusic, UParty, UPartyQuizMedia, UPartyQuizRules;

var
  Tracks: array[0..1] of TLines;
  Track, FirstBeat, Offset: integer;

procedure Check(Value: boolean; const Failure: string);
begin
  if not Value then raise Exception.Create(Failure);
end;

procedure CheckRules;
var
  Game: TPartyGame;
  Rules: TPartyQuizRules;
  Participants: TQuizParticipants;
  Fields: TQuizFields;
  Points: TQuizTeamPoints;
  Mode, I, AudienceModes: integer;
  Option: UTF8String;

  procedure CheckGuess(const Id, Artist, Title: UTF8String; Elapsed: integer;
    const Expected: UTF8String);
  var
    Accepted: TQuizFields;
    Actual, Field: UTF8String;
  begin
    Accepted := Rules.Guess(Id, Artist, Title, Elapsed);
    Actual := '';
    for Field in Accepted do Actual := Actual + Field + ' ';
    Check(Trim(Actual) = Expected, 'Unexpected accepted quiz fields for ' + string(Id));
  end;

begin
  Game := TPartyGame.Create;
  try
    Game.RegisterStockPresets;
    Mode := -1;
    AudienceModes := 0;
    for I := 0 to High(Game.Modes) do
    begin
      Option := Game.Modes[I].SessionOption;
      if Option = 'guess_song' then Mode := I
      else if ((Option = 'audience_choice') or (Option = 'rapid_tap') or (Option = 'spectator_challenge')) and
              Game.Modes[I].CanParty and (Game.Modes[I].Parent < 0) then Inc(AudienceModes);
    end;
    Check(AudienceModes = 3, 'Register all audience modes natively');
    Check((Mode >= 0) and Game.Modes[Mode].PrivateQuiz and (Game.Modes[Mode].Parent < 0), 'Register native quiz');
    Check((Length(Game.Modes[Mode].Options) = 4) and
      (Game.Modes[Mode].Options[0].DefaultValue = 3) and
      (Game.Modes[Mode].Options[3].ValueLabels[0] = 'PARTY_QUIZ_REVEAL'), 'Preserve quiz options');
    Rules := TPartyQuizRules.Create(Game.Modes[Mode]);
    try
      Fields := ['artist', 'title'];
      SetLength(Participants, 3);
      Participants[0].Id := 'phone1';
      Participants[1].Id := 'phone2';
      Participants[2].Id := 'local-team-2';
      Participants[2].Team := 1;
      Check(Rules.Start('Beyoncé', 'T.N.T.', Fields, Participants, true), 'Open quiz');
      Check(Rules.ClueFor(-1, true) = '', 'Ignore invalid start time');
      Check(Rules.ClueFor(14999, true) = 'melody', 'First phase');
      Check(Rules.ClueFor(15000, true) = 'instrumental', 'Backing at 15 seconds');
      Check(Rules.ClueFor(30000, true) = 'full', 'Full song at 30 seconds');
      Check(Rules.ClueFor(60000, true) = '', 'Close at 60 seconds');
      CheckGuess('spectator', 'Beyonce', 'TNT', 1000, '');
      CheckGuess('phone1', 'wrong', 't n t', 14999, 'title');
      CheckGuess('phone2', '', 'TNT', 14999, 'title');
      CheckGuess('phone1', '', 'TNT', 15000, '');
      CheckGuess('phone2', 'BEYONCE', '', 15000, 'artist');
      CheckGuess('phone1', 'Beyonce', '', 53000, 'artist');
      CheckGuess('local-team-2', 'Beyonce', '', 59999, 'artist');
      CheckGuess('local-team-2', '', 'TNT', 60000, '');
      Check(Rules.Scores(2, Points) and (Points[0] = 5) and (Points[1] = 1), 'Credit each team field once');

      Fields := ['artist'];
      Check(Rules.Start('AC/DC', 'T.N.T.', Fields, Participants, false), 'Start a fresh question');
      Check(Rules.Scores(2, Points) and (Points[0] = 0) and (Points[1] = 0), 'Reset question scores');
      Check(Rules.ClueFor(29999, false) = 'melody', 'No backing phase without a track');
      CheckGuess('phone1', 'AC DC', 'TNT', 29000, 'artist');
      Check(Rules.Scores(2, Points) and (Points[0] = 3) and (Points[1] = 0), 'Reset locks and use three-point melody');
      Check(not Rules.Start('?!', '', Fields, Participants, false), 'Reject unmatchable answer');
    finally
      Rules.Free;
    end;
  finally
    Game.Free;
  end;
end;

begin
  SetLength(Tracks[0].Lines, 1);
  SetLength(Tracks[0].Lines[0].Notes, 2);
  Tracks[0].Lines[0].Notes[0].NoteType := ntFreestyle;
  Tracks[0].Lines[0].Notes[0].Duration := 40;
  Tracks[0].Lines[0].Notes[1].NoteType := ntNormal;
  Check(not FindQuizMelody(Tracks, Track, FirstBeat, Offset), 'Ignore freestyle and zero-length notes');
  Tracks[0].Lines[0].Notes[1].StartBeat := 20;
  Tracks[0].Lines[0].Notes[1].Duration := 4;
  Tracks[1] := Default(TLines);
  SetLength(Tracks[1].Lines, 1);
  SetLength(Tracks[1].Lines[0].Notes, 1);
  Tracks[1].Lines[0].Notes[0].NoteType := ntGolden;
  Tracks[1].Lines[0].Notes[0].StartBeat := 14;
  Tracks[1].Lines[0].Notes[0].Duration := 4;
  Check(FindQuizMelody(Tracks, Track, FirstBeat, Offset) and (Track = 1) and (FirstBeat = 14),
    'Use the first sung pitched note even when it is on a second track');

  Check(QuizVideoCropScale(1, 0, false, false, false) = 0, 'Missing video stays hidden');
  Check(QuizVideoCropScale(1, 0, false, true, true) = 0, 'Skip prevents immediate clue video');
  Check(QuizVideoCropScale(0, 5000, true, true, true) = 0, 'Skip also prevents video during reveal');
  Check(QuizVideoCropScale(0, 5000, false, false, true) = 0, 'Default holds video for the reveal');
  Check(QuizVideoCropScale(0, 0, true, false, true) = 1, 'Default reveals full frame');
  Check(QuizVideoCropScale(2, 29999, false, false, true) = 0, 'Final-phase video waits');
  Check(QuizVideoCropScale(2, 30000, false, false, true) = 1, 'Final-phase video opens at 30 seconds');
  Check(Abs(QuizVideoCropScale(1, 0, false, false, true) - 0.2) < 1e-10, 'Zoom starts at 5x');
  Check(QuizVideoCropScale(1, 30000, false, false, true) = 1, 'Zoom finishes at the full frame');

  CheckRules;
  WriteLn('PASS: quiz melody selection, video policy and native accent/deadline scoring.');
end.
