// SPDX-License-Identifier: GPL-2.0-or-later
unit UPartyConfiguredPresentation;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses UPartyChoirRules, UPartyMicHandoff, UPartyRace, USingScores;

type
  TPartyConfiguredPresentation = record
  private type
    TPhone = record
      Id: UTF8String;
      Slot, Floor: integer;
    end;
    TTeamChoir = record
      Timeline: TPartyPhraseCues;
      Samples: TPartyChoirSamples;
      Phones: array of TPhone;
      Credit: TPartyChoirCredit;
      Phase: TPartyCuePhase;
      FloorAt: double;
    end;
  private
    FChoirEnabled: boolean;
    FVoices, FLastLine: integer;
    FShared, FPassMic, FPlaybackKnown: boolean;
    FPlayback: cardinal;
    FSharedTimeline: TPartyPhraseCues;
    FSharedSelected: array of boolean;
    FSharedTotals: TPartySharedScores;
    FChoirs: array of TTeamChoir;
    FRosters: TPartyHandoffRosters;
    FRows: TPartyScoreRows;
    FMessage: UTF8String;
    FHandoff: TPartyHandoffState;
    FMessageEnd: double;
    procedure UpdateChoir(var Choir: TTeamChoir; Position: double; Team: integer);
    function Bonus(Team: integer): integer;
  public
    procedure Start(ChoirEnabled, Shared, PassMic: boolean);
    procedure Restart;
    procedure SongLoaded;
    procedure SettleLine(Track, Line: integer; const ExactScores: array of double);
    procedure Update;
    procedure ModifyScores(var Scores: TPartyRaceScores);
    procedure Publish(const Scores: TPartyRaceScores; const Eliminated: array of integer);
    procedure ClearSingingCues;
    procedure Clear;
  end;

implementation

uses
  Math, SysUtils, UAudioCalibrationSessions, UGraphic, ULanguage, UMusic, UNote,
  UParty, URecord, URemoteBridgeIPC, USong;

type
  TTrackChoir = record
    Ready: boolean;
    Timeline: TPartyPhraseCues;
    Samples: TPartyChoirSamples;
  end;

var
  CaptureAnalysis: TCaptureBuffer;

function RandomDraw: double;
begin
  Result := Random;
end;

function ReadChart(Song: TSong; Track: integer): TPartyCueChart;
var
  Index, LastBeat, Count: integer;
  Note: TLineFragment;
begin
  Result := nil;
  if (Track < 0) or (Track > High(Song.Tracks)) then Exit;
  SetLength(Result, Length(Song.Tracks[Track].Lines));
  for Index := 0 to High(Result) do
    with Song.Tracks[Track].Lines[Index] do
    begin
      Result[Index].First := GetTimeFromBeat(StartBeat, Song);
      Result[Index].Lyric := Lyric;
      Result[Index].Scored := ScoreValue > 0;
      LastBeat := StartBeat;
      Count := 0;
      SetLength(Result[Index].Notes, Length(Notes));
      for Note in Notes do
      begin
        LastBeat := Max(LastBeat, Note.EndBeat);
        if Note.ScoreExcluded then Continue;
        if Note.NoteType in [ntGolden, ntRapGolden] then Result[Index].Golden := true;
        if not (Note.NoteType in [ntNormal, ntGolden]) then Continue;
        with Result[Index].Notes[Count] do
        begin
          First := GetTimeFromBeat(Note.StartBeat, Song);
          Last := GetTimeFromBeat(Note.EndBeat, Song);
          Tone := Note.Tone;
        end;
        Inc(Count);
      end;
      SetLength(Result[Index].Notes, Count);
      Result[Index].Last := GetTimeFromBeat(LastBeat, Song);
    end;
end;

function ChoirCaption(Phase: TPartyCuePhase): UTF8String;
begin
  case Phase of
    pcpReady: Result := Language.Translate('PARTY_CHOIR_READY');
    pcpSing: Result := Language.Translate('PARTY_CHOIR_SING');
    else Result := '';
  end;
end;

function SharedCaption(Phase: TPartyCuePhase): UTF8String;
begin
  case Phase of
    pcpReady: Result := Language.Translate('PARTY_SHARED_LINES_READY');
    pcpSing: Result := Language.Translate('PARTY_SHARED_LINES_SING');
    else Result := '';
  end;
end;

procedure SendChoirCue(Phase: TPartyCuePhase; Team: integer);
const
  Names: array[ TPartyCuePhase ] of UTF8String = ('clear', 'ready', 'sing');
begin
  ScreenSing.SendAudienceCue(Names[Phase], ChoirCaption(Phase), Team + 1);
end;

function ReadChoir(const Id: UTF8String; Slot: integer; SongTime: double;
  out Rms, Pitch: integer): boolean;
var
  Offset: double;
  CaptureTrimMs: integer;
  Phone: TPartyChoirPhone;
begin
  Result := false;
  if (Slot < 1) or not Assigned(RemoteBridgeIPC) or
     (Slot > RemoteBridgeIPC.PhoneMicSlotLimit) or not ScreenSing.ShowFinish or ScreenSing.Paused then Exit;
  Offset := LyricsState.Tempo.ToPlayback(SongTime) - LyricsState.Tempo.ToPlayback(LyricsState.FrameTime);
  if (Offset < -1) or (Offset > 0) then Exit;
  CaptureTrimMs := ConfiguredPhoneCaptureOffsetMs(Slot - 1);
  if CaptureTrimMs <> UnavailablePhoneCaptureOffset then Offset := Offset + CaptureTrimMs / 1000;
  if Offset > 0 then Exit;
  // The frozen roster determines the denominator. Current connection and ownership
  // still determine whether this phone can contribute a hit to the sample.
  for Phone in Party.ChoirPhones(false) do
    if (Phone.Id = Id) and (Phone.Slot = Slot) then
    begin
      if not Assigned(CaptureAnalysis) then CaptureAnalysis := TCaptureBuffer.Create;
      Exit(CaptureAnalysis.AnalyzeOwnedChoirWindow(Slot - 1, Id,
        LyricsState.FrameHostUs + Round(Offset * 1000000), Rms, Pitch));
    end;
end;

procedure TPartyConfiguredPresentation.ClearSingingCues;
var Team: integer;
begin
  if not Assigned(ScreenSing) then Exit;
  for Team := 0 to High(FChoirs) do
    if FChoirs[Team].Phase <> pcpNone then
    begin
      SendChoirCue(pcpNone, Team);
      FChoirs[Team].Phase := pcpNone;
    end;
  if FMessage <> '' then ScreenSing.SetPerformanceMessage('');
  FMessage := '';
  FMessageEnd := 0;
end;

procedure TPartyConfiguredPresentation.Clear;
begin
  ClearSingingCues;
  Self := Default(TPartyConfiguredPresentation);
end;

procedure TPartyConfiguredPresentation.Start(ChoirEnabled, Shared, PassMic: boolean);
begin
  Clear;
  FChoirEnabled := ChoirEnabled;
  FShared := Shared;
  FPassMic := PassMic;
  FVoices := Party.TeamVoiceCount;
  if FShared then SetLength(FSharedTotals, Length(Party.RoundTeams));
end;

procedure TPartyConfiguredPresentation.Restart;
var Team: integer;
begin
  ClearSingingCues;
  FPlaybackKnown := false;
  FLastLine := 0;
  FHandoff := Default(TPartyHandoffState);
  FRows := nil;
  for Team := 0 to High(FSharedTotals) do FSharedTotals[Team] := 0;
  for Team := 0 to High(FChoirs) do
    with FChoirs[Team] do
    begin
      FloorAt := -Infinity;
      Credit.Start(Length(Phones), Length(Samples));
    end;
end;

procedure TPartyConfiguredPresentation.SongLoaded;
var
  Chart: TPartyCueChart;
  Tracks: array of TTrackChoir;
  Team, Track, Count: integer;
  Cue: TPartyPhraseCue;
  Frozen: TPartyChoirPhones;
  Phone: TPartyChoirPhone;
begin
  ClearSingingCues;
  FPlaybackKnown := false;
  FLastLine := 0;
  FSharedTimeline := nil;
  FSharedSelected := nil;
  FChoirs := nil;
  if FPassMic and (Length(FRosters) = 0) then
  begin
    SetLength(FRosters, Length(Party.RoundTeams));
    for Team := 0 to High(FRosters) do FRosters[Team] := Party.PassMicRoster(Team);
  end;
  if not Assigned(CurrentSong) then Exit;
  if FShared then
  begin
    Chart := ReadChart(CurrentSong, 0);
    FSharedTimeline := PlanPartyPhrases(Chart, @RandomDraw, true, false);
    SetLength(FSharedSelected, Length(Chart));
    for Cue in FSharedTimeline do FSharedSelected[Cue.Line] := true;
    if Length(FSharedTimeline) = 0 then
    begin
      FMessage := Language.Translate('PARTY_SHARED_LINES_EMPTY');
      ScreenSing.SetPerformanceMessage(FMessage);
    end;
  end;
  if not FChoirEnabled or (Length(Player) <> Length(Party.RoundTeams) * FVoices) then Exit;
  Frozen := Party.FreezeChoirRoster;
  SetLength(FChoirs, Length(Party.RoundTeams));
  SetLength(Tracks, Length(CurrentSong.Tracks));
  for Phone in Frozen do
  begin
    Team := Phone.Team - 1;
    if (Team < 0) or (Team > High(FChoirs)) then Continue;
    Count := Length(FChoirs[Team].Phones);
    SetLength(FChoirs[Team].Phones, Count + 1);
    FChoirs[Team].Phones[Count].Id := Phone.Id;
    FChoirs[Team].Phones[Count].Slot := Phone.Slot;
  end;
  for Team := 0 to High(FChoirs) do
    if Length(FChoirs[Team].Phones) = 0 then
    begin
      FChoirs := nil;
      Exit;
    end;
  for Team := 0 to High(FChoirs) do
  begin
    Track := Player[Team * FVoices].Track;
    if (Track < 0) or (Track > High(Tracks)) then Continue;
    if not Tracks[Track].Ready then
    begin
      Chart := ReadChart(CurrentSong, Track);
      Tracks[Track].Timeline := PlanPartyPhrases(Chart, @RandomDraw, false, true);
      Tracks[Track].Samples := BuildPartyChoirSamples(Chart, Tracks[Track].Timeline);
      Tracks[Track].Ready := true;
    end;
    with FChoirs[Team] do
    begin
      Timeline := Tracks[Track].Timeline;
      Samples := Tracks[Track].Samples;
      FloorAt := -Infinity;
      Credit.Start(Length(Phones), Length(Samples));
    end;
  end;
end;

procedure TPartyConfiguredPresentation.SettleLine(Track, Line: integer; const ExactScores: array of double);
var Shared: boolean;
begin
  if not FShared or (Track <> 1) or (Line <= FLastLine) then Exit;
  Shared := (Line <= Length(FSharedSelected)) and FSharedSelected[Line - 1];
  if SettlePartySharedPhrase(FSharedTotals, FVoices, Shared, ExactScores) then FLastLine := Line;
end;

procedure TPartyConfiguredPresentation.UpdateChoir(var Choir: TTeamChoir; Position: double; Team: integer);
var
  Phase: TPartyCuePhase;
  Sample: TPartyChoirSample;
  Phone, Rms, Pitch, Hits: integer;
begin
  Phase := PartyCueAt(Choir.Timeline, Position);
  if Phase <> Choir.Phase then
  begin
    SendChoirCue(Phase, Team);
    Choir.Phase := Phase;
  end;
  if not Choir.Credit.Valid then Exit;
  while Choir.Credit.Settled < Length(Choir.Samples) do
  begin
    Sample := Choir.Samples[Choir.Credit.Settled];
    if (Choir.FloorAt <> Sample.PhraseStart) and (Position >= Sample.PhraseStart + 0.04) then
    begin
      Choir.FloorAt := Sample.PhraseStart;
      for Phone := 0 to High(Choir.Phones) do
        with Choir.Phones[Phone] do
          if ReadChoir(Id, Slot, Sample.PhraseStart - 0.24, Rms, Pitch) then Floor := Rms else Floor := -1;
    end;
    if Sample.Time > Position - 0.28 then Break;
    Hits := 0;
    if Position - Sample.Time < 0.85 then
      for Phone := 0 to High(Choir.Phones) do
        with Choir.Phones[Phone] do
          if (Floor >= 0) and ReadChoir(Id, Slot, Sample.Time, Rms, Pitch) and
             ChoirCaptureMatches(Floor, Rms, Pitch, Sample.Tone) then Inc(Hits);
    Choir.Credit.Settle(Choir.Credit.Settled, Hits);
  end;
end;

function HandoffSinger(const Roster: TPartyHandoffRoster; Turn: integer): UTF8String;
begin
  Result := '';
  if Length(Roster) > 0 then Result := Roster[(Max(1, Turn) - 1) mod Length(Roster)];
end;

procedure TPartyConfiguredPresentation.Update;
var
  Position: double;
  Team: integer;
  ChoirPhase: TPartyCuePhase;
  Names, Caption: UTF8String;
  WarningEnd, WarningDuration: double;
begin
  Position := LyricsState.FrameTime;
  if FPlaybackKnown and (FPlayback <> ScreenSing.PlaybackRevision) then
  begin
    ClearSingingCues;
    for Team := 0 to High(FChoirs) do FChoirs[Team].Credit.Valid := false;
  end;
  FPlayback := ScreenSing.PlaybackRevision;
  FPlaybackKnown := true;

  ChoirPhase := pcpNone;
  for Team := 0 to High(FChoirs) do
  begin
    UpdateChoir(FChoirs[Team], Position, Team);
    if FChoirs[Team].Phase > ChoirPhase then ChoirPhase := FChoirs[Team].Phase;
  end;
  Caption := SharedCaption(PartyCueAt(FSharedTimeline, Position));
  if (Caption = '') and FShared and (Length(FSharedTimeline) = 0) then
    Caption := Language.Translate('PARTY_SHARED_LINES_EMPTY');
  if Caption = '' then Caption := ChoirCaption(ChoirPhase);
  WarningEnd := 0;
  WarningDuration := 0;
  if FPassMic then
  begin
    FHandoff := ScreenSing.PassMicTiming(Position);
    if FHandoff.WarningDuration > 0 then
    begin
      Names := '';
      for Team := 0 to High(FRosters) do
        if Length(FRosters[Team]) > 1 then
        begin
          if Names <> '' then Names := Names + ' / ';
          Names := Names + HandoffSinger(FRosters[Team], FHandoff.Turn + 1);
        end;
      if Names <> '' then
      begin
        Caption := StringReplace(Language.Translate('PARTY_PASS_MIC_NEXT'), '{names}', Names, []);
        if Length(Caption) > 180 then Caption := Language.Translate('PARTY_PASS_MIC_SOON');
        WarningEnd := FHandoff.WarningEnd;
        WarningDuration := FHandoff.WarningDuration;
      end;
    end;
  end;
  if (FMessage <> Caption) or (FMessageEnd <> WarningEnd) then
  begin
    ScreenSing.SetPerformanceMessage(Caption, WarningEnd, WarningDuration);
    FMessage := Caption;
    FMessageEnd := WarningEnd;
  end;
end;

function TPartyConfiguredPresentation.Bonus(Team: integer): integer;
begin
  Result := 0;
  if Team <= High(FChoirs) then Result := FChoirs[Team].Credit.Points;
end;

procedure TPartyConfiguredPresentation.ModifyScores(var Scores: TPartyRaceScores);
var Team: integer;
begin
  for Team := 0 to High(Scores) do
  begin
    if FShared and (Team <= High(FSharedTotals)) then Scores[Team] := Floor(FSharedTotals[Team] + 0.5);
    Inc(Scores[Team], Bonus(Team));
  end;
end;

procedure TPartyConfiguredPresentation.Publish(const Scores: TPartyRaceScores;
  const Eliminated: array of integer);
var
  Team, Voice, Lane, Points, BonusPoints: integer;
  NewCaption, Singer: UTF8String;
  OutOfRound, Changed: boolean;
begin
  if (FVoices < 1) or (Length(Scores) <> Length(Party.RoundTeams)) or
     (Length(Player) <> Length(Scores) * FVoices) then Exit;
  Changed := Length(FRows) <> Length(Scores);
  SetLength(FRows, Length(Scores));
  for Team := 0 to High(FRows) do
    with FRows[Team] do
    begin
      Members := [];
      for Voice := 0 to FVoices - 1 do Include(Members, Team * FVoices + Voice);
      NewCaption := Party.RoundTeams[Team].Name;
      if FPassMic and (Team <= High(FRosters)) then
      begin
        Singer := HandoffSinger(FRosters[Team], FHandoff.Turn);
        if Singer <> '' then
        begin
          Lane := Team * FVoices + 1;
          ScreenSing.PlayerNames[Lane] := Singer;
          ScreenSing.PlayerDuetNames[Lane] := Singer;
          NewCaption := NewCaption + ' / ' + Singer;
        end;
      end;
      OutOfRound := (Team <= High(Eliminated)) and (Eliminated[Team] <> 0);
      if OutOfRound then NewCaption := NewCaption + ' (' + Language.Translate('PARTY_SURVIVAL_OUT') + ')';
      if Caption <> NewCaption then
      begin
        Caption := NewCaption;
        Changed := true;
      end;

      if Value <> Scores[Team] then Changed := true;
      Value := Scores[Team];
      Maximum := Max(PartyRaceFull, Value);
      if not FChoirEnabled then Continue;
      HasChoirBonus := true;
      if OutOfRound and (Length(Contributions) > 0) then Continue;
      BonusPoints := Bonus(Team);
      if ChoirBonus <> BonusPoints then Changed := true;
      ChoirBonus := BonusPoints;
      if Length(Contributions) <> FVoices + 1 then
      begin
        SetLength(Contributions, FVoices + 1);
        Changed := true;
      end;
      for Voice := 0 to FVoices - 1 do
      begin
        Lane := Team * FVoices + Voice;
        Points := Player[Lane].ScoreTotalInt;
        Singer := Party.TeamSingerName(Team, Voice);
        if Singer = '' then Singer := Player[Lane].Name;
        if (Contributions[Voice].Points <> Points) or (Contributions[Voice].LabelText <> Singer) then
          Changed := true;
        Contributions[Voice].LabelText := Singer;
        Contributions[Voice].Points := Points;
      end;
      Contributions[FVoices].LabelText := Language.Translate('PARTY_CHOIR_BONUS');
      Contributions[FVoices].Points := BonusPoints;
    end;
  if Changed or (Length(ScreenSing.Scores.CurrentTeamRows) <> Length(FRows)) then
    ScreenSing.Scores.SetPartyRows(FRows);
end;

finalization
  CaptureAnalysis.Free;

end.
