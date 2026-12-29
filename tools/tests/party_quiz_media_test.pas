program PartyQuizMediaTest;

{$MODE Delphi}{$H+}{$codepage utf8}

uses
  {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  SysUtils, UMusic, UParty, UPartyQuizMedia, UPartyQuizRules;

var
  Tracks: array[0..1] of TLines;
  Track, FirstBeat, Offset: integer;
  Mix: TQuizMix;

procedure Check(Value: boolean; const Failure: string);
begin
  if not Value then raise Exception.Create(Failure);
end;

procedure CheckHints;
var
  Rules: TPartyQuizRules;
  Previous, Current, Initial: UTF8String;
  Step, I, Revealed: integer;
  Varied: boolean;
begin
  Rules := TPartyQuizRules.Create;
  try
    Check(Rules.Start('ABCDEFGHIJKLMNOPQRST', 'abcdefghijklmnopqrst', ['artist', 'title'], nil, false),
      'Start a question with both hints');
    Initial := '____________________ / ____________________';
    Previous := Rules.HintFor(0);
    Check((Previous = Initial) and (Rules.HintFor(13749) = Initial), 'Every letter starts hidden');
    for Step := 1 to 4 do
    begin
      Current := Rules.HintFor(Step * 13750);
      Revealed := 0;
      for I := 1 to Length(Current) do
        if Current[I] <> Previous[I] then
        begin
          Check((Previous[I] = '_') and (Current[I] <> '_'), 'Previously shown letters stay revealed');
          Inc(Revealed);
        end;
      Check(Revealed = 1, 'Reveal one new position across both fields per step');
      Check(Rules.HintFor(Step * 13750 + 1) = Current, 'Stable hints between steps');
      Previous := Current;
    end;
    Check((Rules.HintFor(59999) = Current) and (Rules.HintFor(0) = Initial),
      'Stop at the reveal budget and keep the original mask stable');
    Revealed := 0;
    for I := 1 to 20 do
      if Current[I] <> '_' then Inc(Revealed);
    Check(Revealed = 2, 'The reveal budget is applied per field');
    Varied := false;
    RandSeed := 31;
    for I := 1 to 8 do
    begin
      Check(Rules.Start('ABCDEFGHIJKLMNOPQRST', 'abcdefghijklmnopqrst', ['artist', 'title'], nil, false),
        'Start a fresh question');
      Varied := Varied or (Rules.HintFor(59999) <> Current);
    end;
    Check(Varied, 'A fresh question samples new random letter positions');

    Check(Rules.Start('Unrequested Artist', 'é / Ǉ-𐐀', ['title'], nil, false), 'Start a Unicode title-only question');
    Check(Rules.HintFor(0) = '_ / _-_', 'Mask Unicode letters and combining marks while preserving separators');
    Current := Rules.HintFor(59999);
    Check((Current = 'é / _-_') or (Current = '_ / Ǉ-_') or (Current = '_ / _-𐐀'),
      'A revealed Unicode letter keeps its combining marks and surrogate pair');
    Check((Rules.AnswerFor('artist') = '') and (Rules.AnswerFor('title') = 'é / Ǉ-𐐀'),
      'Expose the original answer only for the requested field');

    Check(Rules.Start('É', 'Unrequested Title', ['artist'], nil, false), 'Start a one-letter question');
    Check((Rules.HintFor(0) = '_') and (Rules.HintFor(59999) = '_'), 'Never reveal a whole one-letter answer early');
  finally
    Rules.Free;
  end;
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
              Game.Modes[I].CanParty then Inc(AudienceModes);
    end;
    Check(AudienceModes = 3, 'Register all audience modes natively');
    Check((Mode >= 0) and Game.Modes[Mode].PrivateQuiz, 'Register native quiz');
    Check((Length(Game.Modes[Mode].Options) = 5) and
      (Game.Modes[Mode].Options[4].Key = 'phone') and
      (Game.Modes[Mode].Options[4].DefaultValue = 0) and
      (Game.Modes[Mode].Options[4].ValueLabels[1] = 'PARTY_QUIZ_BUZZER') and
      (Game.Modes[Mode].Options[0].DefaultValue = 3) and
      (Game.Modes[Mode].Options[3].ValueLabels[0] = 'PARTY_QUIZ_REVEAL') and
      (Game.Modes[Mode].Options[3].DefaultValue = 1), 'Use zoom next to the retained quiz options');
    Rules := TPartyQuizRules.Create;
    try
      Fields := ['artist', 'title'];
      SetLength(Participants, 3);
      Participants[0].Id := 'phone1';
      Participants[1].Id := 'phone2';
      Participants[2].Id := 'local-team-2';
      Participants[2].Team := 1;
      Check(Rules.Start('Artist', 'Home (Duett)', Fields, Participants, false), 'Tagged duet');
      Check(Rules.AnswerFor('title') = 'Home', 'Omit chart label in reveal');
      Check(Rules.HintFor(0) = '______ / ____', 'Omit chart label in hints');
      CheckGuess('phone1', '', 'Home', 1000, 'title');
      CheckGuess('local-team-2', '', 'Home (Duett)', 1000, 'title');
      Check(Rules.Start('Artist', 'Home (Again) [Édition spéciale]', Fields, Participants, false), 'Multiple labels');
      Check(Rules.AnswerFor('title') = 'Home', 'Omit both groups from reveal');
      CheckGuess('phone1', '', 'Home', 1000, 'title');
      CheckGuess('phone2', '', 'Home (Again)', 1000, 'title');
      CheckGuess('local-team-2', '', 'Home (Again) [Édition spéciale]', 1000, 'title');
      Check(Rules.Start('Band (Live)', '[二重唱] Take (Live [2026]) Me [Mix] Home', Fields, Participants, false), 'Nested labels');
      Check(Rules.AnswerFor('title') = 'Take Me Home', 'Keep words between groups');
      CheckGuess('phone1', 'Band', 'Take Me', 1000, '');
      CheckGuess('phone1', 'Band (Live)', 'Take Me Home', 1000, 'artist title');
      Check(Rules.Start('Artist', 'Home [Again)', Fields, Participants, false), 'Mismatched brackets');
      Check(Rules.AnswerFor('title') = 'Home [Again)', 'Preserve malformed title');
      CheckGuess('phone1', '', 'Home', 1000, '');
      Check(Rules.Start('Artist', '(Duet)', Fields, Participants, false), 'Never erase entire title');
      Check(Rules.AnswerFor('title') = '(Duet)', 'Retain bracket-only title');
      CheckGuess('phone1', '', '', 1000, '');
      CheckGuess('phone1', '', 'Duet', 1000, 'title');
      Check(Rules.Start('Artist', 'Example Title (Live)', Fields, Participants, true), 'Variant quiz');
      CheckGuess('phone1', 'Example Title [Radio Edit]', '', 1200, '');
      Check(Rules.LastMisses[qfArtist] = '', 'Hide normalized title entered as artist');
      Check(Rules.Start('Beyoncé', 'T.N.T.', Fields, Participants, true), 'Open quiz');
      Check(Rules.ClueFor(-1) = '', 'Ignore invalid start time');
      Check(Rules.ClueFor(14999) = 'melody', 'First phase');
      Check(Rules.ClueFor(15000) = 'instrumental', 'Backing at 15 seconds');
      Check(Rules.ClueFor(30000) = 'full', 'Full song at 30 seconds');
      Check(Rules.ClueFor(60000) = '', 'Close at 60 seconds');
      CheckGuess('spectator', 'Not eligible', 'Nope', 1000, '');
      Check((Rules.LastMisses[qfArtist] = '') and (Rules.LastMisses[qfTitle] = ''), 'Ignore spectators');
      CheckGuess('phone1', 'TNT', 'Beyonce', 1200, '');
      Check((Rules.LastMisses[qfArtist] = '') and (Rules.LastMisses[qfTitle] = ''), 'Hide swapped answers');
      CheckGuess('phone1', ' Other band ', 'My guess', 1400, '');
      Check((Rules.LastMisses[qfArtist] = 'Other band') and (Rules.LastMisses[qfTitle] = 'My guess'),
        'Both incorrect fields can be shown');
      CheckGuess('phone1', 'Late', 'Late', 60000, '');
      Check((Rules.LastMisses[qfArtist] = '') and (Rules.LastMisses[qfTitle] = ''), 'Drop late submissions');
      CheckGuess('phone1', 'wrong', 't n t', 14999, 'title');
      Check((Rules.LastMisses[qfArtist] = 'wrong') and (Rules.LastMisses[qfTitle] = ''), 'Hide accepted fields');
      CheckGuess('phone1', '', 'Locked', 15000, '');
      Check((Rules.LastMisses[qfArtist] = '') and (Rules.LastMisses[qfTitle] = ''), 'Ignore blank and locked fields');
      Check(Rules.TeamScore(0) = 3751, 'Show the first accepted phone answer in the live team score');
      CheckGuess('phone2', '', 'TNT', 14999, 'title');
      CheckGuess('phone1', '', 'TNT', 15000, '');
      CheckGuess('phone2', 'BEYONCE', '', 15000, 'artist');
      CheckGuess('phone1', 'Beyonce', '', 53000, 'artist');
      CheckGuess('local-team-2', 'Beyonce', '', 59999, 'artist');
      CheckGuess('local-team-2', '', 'TNT', 60000, '');
      Check(Rules.Scores(2, Points) and (Points[0] = 7501) and (Points[1] = 1),
        'Use the earliest correct answer per team field, with 1 point just before time runs out');

      Check(Rules.Start('Beyoncé', 'T.N.T.', Fields, Participants, true), 'Start an equal-field question');
      CheckGuess('phone1', 'Beyonce', '', 0, 'artist');
      Check(Rules.TeamScore(0) = 5000, 'An immediate artist answer earns half');
      CheckGuess('phone2', '', 'TNT', 0, 'title');
      Check(Rules.TeamScore(0) = QuizMaxPoints, 'Teammates can earn the full score together');
      CheckGuess('local-team-2', 'Beyonce', 'TNT', 30000, 'artist title');
      Check(Rules.TeamScore(1) = 5000, 'Both fields halfway through earn half the maximum');

      Fields := ['artist'];
      Check(Rules.Start('AC/DC', 'T.N.T.', Fields, Participants, false), 'Start a fresh question');
      Check(Rules.Scores(2, Points) and (Points[0] = 0) and (Points[1] = 0), 'Reset question scores');
      Check(Rules.ClueFor(29999) = 'melody', 'No backing phase without a track');
      CheckGuess('phone1', 'AC DC', 'Not requested', 29000, 'artist');
      Check(Rules.LastMisses[qfTitle] = '', 'Ignore unrequested fields');
      Check(Rules.Scores(2, Points) and (Points[0] = 5167) and (Points[1] = 0),
        'A single requested field is worth the full time-based score');
      Check(not Rules.Start('?!', '', Fields, Participants, false), 'Reject unmatchable answer');
    finally
      Rules.Free;
    end;
  finally
    Game.Free;
  end;
end;

begin
  SetMultiByteConversionCodePage(CP_UTF8);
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
  Check(QuizVideoCropScale(0, 5000, false, false, true) = 0, 'Reveal-only holds the video');
  Check(QuizVideoCropScale(0, 0, true, false, true) = 1, 'Reveal-only opens the full frame');
  Check(QuizVideoCropScale(2, 29999, false, false, true) = 0, 'Final-phase video waits');
  Check(QuizVideoCropScale(2, 30000, false, false, true) = 1, 'Final-phase video opens at 30 seconds');
  Check(Abs(QuizVideoCropScale(1, 0, false, false, true) - 0.1) < 1e-10, 'Zoom starts at 10x');
  Check(QuizVideoCropScale(1, 30000, false, false, true) < 0.4, 'Stay zoomed when the full track starts');
  Check(QuizVideoCropScale(1, 60000, false, false, true) = 1, 'Zoom finishes at the full frame');
  Mix := QuizAudioMix(1000, true);
  Check((Mix.Synth = 1) and (Mix.Backing = 0) and (Mix.Full = 0), 'First clue is synth only');
  Mix := QuizAudioMix(17500, true);
  Check((Mix.Synth = 0.5) and (Mix.Backing = 0.5) and (Mix.Full = 0), 'Mix in karaoke gradually');
  Mix := QuizAudioMix(25000, true);
  Check((Mix.Synth = 0) and (Mix.Backing = 1) and (Mix.Full = 0), 'Karaoke reaches full level');
  Mix := QuizAudioMix(32500, true);
  Check((Mix.Synth = 0) and (Mix.Backing = 0.5) and (Mix.Full = 0.5), 'Crossfade aligned recordings');
  Mix := QuizAudioMix(40000, true);
  Check((Mix.Synth = 0) and (Mix.Backing = 0) and (Mix.Full = 1), 'Full song takes over');
  Mix := QuizAudioMix(32500, false);
  Check((Mix.Synth = 0.5) and (Mix.Backing = 0) and (Mix.Full = 0.5), 'Skip backing when unavailable');
  Mix := QuizAudioMix(60000, true);
  Check((Mix.Synth = 0) and (Mix.Backing = 0) and (Mix.Full = 0), 'End the question quietly');
  CheckHints;
  CheckRules;
  WriteLn('PASS: quiz melody selection, video policy and native accent/deadline scoring.');
end.
