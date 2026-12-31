unit UResultReplay;

{$mode delphi}
{$modeswitch advancedrecords}

interface

uses UReplayPCM, UReplayMix;

type
  TLineExcerpt = record
    First, Last: double;
  end;

  TResultReplay = record
  private
    Best, Weak: TLineExcerpt;
    Take: TVoiceMix;
    Worker: TReplayMix;
    Pending: integer;
    Playing: boolean;
    Status: UTF8String;
    StatusUntil: QWord;
    procedure ChooseLines;
  public
    procedure Clear;
    procedure Prepare;
    function Hint: UTF8String;
    procedure Request(Key: integer);
    procedure Update(var PreviewEnd: real);
  end;

var
  ResultReplay: TResultReplay;

implementation

uses SysUtils, Math, SDL2, UPath, ULanguage, UNote, USong, UMusic;

procedure TResultReplay.Clear;
begin
  DiscardTake;
  if Assigned(Worker) then
  begin
    Worker.Terminate;
    Worker.WaitFor;
  end;
  if Playing then AudioPlayback.Close;
  FreeAndNil(Worker);
  Take := nil;
  Playing := false;
  Pending := 0;
  Status := '';
  Best := Default(TLineExcerpt);
  Weak := Best;
end;

procedure TResultReplay.ChooseLines;
var
  Track, I: integer;
  Points, Highest, Lowest: real;
  Clip: TLineExcerpt;
begin
  Track := Player[0].Track;
  if (Track < 0) or (Track > High(CurrentSong.Tracks)) then Exit;
  Highest := -1;
  Lowest := MaxDouble;
  for I := 0 to CurrentSong.Tracks[Track].High do
    with CurrentSong.Tracks[Track].Lines[I] do
    begin
      if (ScoreValue <= 0) or (Length(Notes) = 0) or
         not GetPlayerSentenceScore(0, Track, I, Points) then Continue;
      Points := Points / ScoreValue;
      Clip.First := Max(0.0, GetTimeFromBeat(Notes[0].StartBeat) - 0.6);
      Clip.Last := GetTimeFromBeat(EndBeat) + 0.6;
      if Points > Highest then
      begin
        Best := Clip;
        Highest := Points;
      end;
      if Points <= Lowest then
      begin
        Weak := Clip;
        Lowest := Points;
      end;
    end;
  if Weak.First = Best.First then Weak.Last := 0;
end;

procedure TResultReplay.Prepare;
begin
  Take := EndTake;
  if PlayersPlay = 1 then ChooseLines;
end;

function TResultReplay.Hint: UTF8String;
begin
  if (Status <> '') and ((Pending <> 0) or (GetTickCount64 < StatusUntil)) then Exit(Status);
  Result := '';
  if Best.Last > 0 then Result := 'F6 ' + Language.Translate('REPLAY_BEST');
  if Weak.Last > 0 then Result := Result + '   F7 ' + Language.Translate('REPLAY_PRACTICE');
  if (Take <> nil) or Assigned(Worker) then
    Result := Trim(Result + '   F8 ' + Language.Translate('REPLAY_MIX') +
      '   F9 ' + Language.Translate('REPLAY_SAVE'));
end;

procedure TResultReplay.Request(Key: integer);
var Backing: IPath;
begin
  if (Pending <> 0) or ((Key = SDLK_F6) and (Best.Last <= 0)) or
    ((Key = SDLK_F7) and (Weak.Last <= 0)) or
    ((Key >= SDLK_F8) and (Take = nil) and not Assigned(Worker)) then Exit;
  if Take <> nil then
  begin
    Backing := nil;
    if Assigned(CurrentSong.Karaoke) and (CurrentSong.Karaoke <> PATH_NONE) then
      Backing := CurrentSong.Path.Append(CurrentSong.Karaoke);
    Worker := TReplayMix.Create(Backing, CurrentSong.Path.Append(CurrentSong.Audio), Take);
    Take := nil;
  end;
  Pending := Key;
  Status := Language.Translate('REPLAY_PREPARING');
end;

procedure TResultReplay.Update(var PreviewEnd: real);
var
  Clip: TLineExcerpt;
  Saved: UTF8String;
  Key: integer;
begin
  if Pending = 0 then Exit;
  if Assigned(Worker) then
  begin
    if not Worker.Finished then Exit;
    Worker.WaitFor;
  end;
  StatusUntil := GetTickCount64 + 4000;
  Key := Pending;
  Pending := 0;
  Status := Language.Translate('REPLAY_FAILED');
  if Assigned(Worker) and (Worker.Wave = nil) then Exit;
  if Key = SDLK_F9 then
  begin
    Status := Language.Translate('REPLAY_SAVE_FAILED');
    try
      Saved := Worker.Save;
      if Saved <> '' then Status := Language.Translate('REPLAY_SAVED') + ' Replays/' +
        ExtractFileName(ExtractFileDir(Saved)) + '/mix.wav';
    except
      on E: Exception do Exit;
    end;
    Exit;
  end;
  Clip := Default(TLineExcerpt);
  if Key = SDLK_F6 then Clip := Best;
  if Key = SDLK_F7 then Clip := Weak;
  AudioPlayback.Stop;
  PreviewEnd := 0;
  if Assigned(Worker) then
  begin
    if not AudioPlayback.Open(Path('replay.wav'), nil, Worker.Wave) then Exit;
  end
  else if not AudioPlayback.Open(CurrentSong.Path.Append(CurrentSong.Audio), nil) then Exit;
  Playing := true;
  PreviewEnd := Clip.Last;
  AudioPlayback.Position := Clip.First;
  AudioPlayback.SetVolume(1.0);
  AudioPlayback.Play;
  Status := '';
end;

end.
