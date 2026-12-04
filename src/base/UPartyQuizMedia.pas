unit UPartyQuizMedia;

{$mode delphi}{$H+}

interface

uses
  UMusic, USong, UPath, MidiOut;

type
  TPartyQuizMedia = class
  private
    FSong: TSong;
    FMelody: TMidiOutput;
    FVideo: IVideo;
    FOrigin: double;
    FInstrumental: boolean;
    FAudioOpen, FVideoSkipped: boolean;
    FCurrentClue: string;
  public
    destructor Destroy; override;
    function Prepare(const Filename: IPath; AllowInstrumental: boolean): boolean;
    function PlayClue(const Clue: string; ElapsedMs: integer): boolean;
    procedure PauseClue;
    procedure ResumeClue;
    procedure StopAudio;
    procedure HideVideo;
    procedure DrawVideo(Mode, ElapsedMs: integer; Revealed: boolean);
    property Song: TSong read FSong;
    property HasInstrumental: boolean read FInstrumental;
  end;

function FindQuizMelody(const Tracks: array of TLines; out Track, FirstBeat, PitchOffset: integer): boolean;
function QuizVideoCropScale(Mode, ElapsedMs: integer; Revealed, Skipped, HasVideo: boolean): double;

implementation

uses
  Math, SysUtils, UIni, UNote;

const
  QuizSeconds = 60;
  FinalClueSeconds = 30;

destructor TPartyQuizMedia.Destroy;
begin
  StopAudio;
  HideVideo;
  FSong.Free;
  inherited;
end;

function FindQuizMelody(const Tracks: array of TLines; out Track, FirstBeat, PitchOffset: integer): boolean;
var
  CandidateTrack, Line, Note, LowTone, HighTone, CandidateBeat: integer;
begin
  Track := -1;
  FirstBeat := High(integer);
  PitchOffset := 0;
  for CandidateTrack := 0 to High(Tracks) do
  begin
    CandidateBeat := High(integer);
    LowTone := High(integer);
    HighTone := Low(integer);
    for Line := 0 to System.High(Tracks[CandidateTrack].Lines) do
      for Note := 0 to System.High(Tracks[CandidateTrack].Lines[Line].Notes) do
        with Tracks[CandidateTrack].Lines[Line].Notes[Note] do
          if (Duration > 0) and (NoteType in [ntNormal, ntGolden]) then
          begin
            CandidateBeat := Min(CandidateBeat, StartBeat);
            LowTone := Min(LowTone, Tone);
            HighTone := Max(HighTone, Tone);
          end;
    if CandidateBeat < FirstBeat then
    begin
      FirstBeat := CandidateBeat;
      Track := CandidateTrack;
      PitchOffset := ChartMidiPitchOffset(LowTone, HighTone);
    end;
  end;
  Result := Track >= 0;
end;

function QuizVideoCropScale(Mode, ElapsedMs: integer; Revealed, Skipped, HasVideo: boolean): double;
var
  Progress: double;
begin
  if Skipped or not HasVideo or (Mode = 3) or ((Mode = 0) and not Revealed) or
     ((Mode = 2) and (ElapsedMs < FinalClueSeconds * 1000) and not Revealed) then Exit(0);
  Result := 1;
  if (Mode = 1) and not Revealed then
  begin
    Progress := EnsureRange(ElapsedMs / (FinalClueSeconds * 1000), 0, 1);
    Result := 1 / (1 + 4 * Sqr(1 - Progress));
  end;
end;

function TPartyQuizMedia.Prepare(const Filename: IPath; AllowInstrumental: boolean): boolean;
var
  Track, FirstBeat, PitchOffset, Line, Note, Pitch: integer;
  NoteStart, NoteEnd: double;
begin
  Result := false;
  StopAudio;
  HideVideo;
  FVideoSkipped := false;
  FInstrumental := false;
  FCurrentClue := '';
  FreeAndNil(FSong);
  FSong := TSong.Create(Filename);
  if not FSong.Analyse then Exit;
  if not FSong.LoadSong(false, false) then Exit;
  if not FindQuizMelody(FSong.Tracks, Track, FirstBeat, PitchOffset) then Exit;
  FOrigin := Max(0, GetTimeFromBeat(FirstBeat, FSong));

  if not Assigned(FSong.Audio) or not AudioPlayback.Open(FSong.Path.Append(FSong.Audio), nil) then Exit;
  Result := AudioPlayback.Length >= FOrigin + QuizSeconds;
  AudioPlayback.Close;
  if not Result then Exit;

  if AllowInstrumental and Assigned(FSong.Karaoke) and FSong.Karaoke.IsSet and
     AudioPlayback.Open(FSong.Path.Append(FSong.Karaoke), nil) then
  begin
    FInstrumental := AudioPlayback.Length > FOrigin + FinalClueSeconds;
    AudioPlayback.Close;
  end;

  FMelody := TMidiOutput.Create(nil);
  if not FMelody.Open then
  begin
    FreeAndNil(FMelody);
    Exit(false);
  end;
  FMelody.SetVolume(EnsureRange(Ini.SfxVolume, 0, 100) / 100);
  for Line := 0 to High(FSong.Tracks[Track].Lines) do
    for Note := 0 to High(FSong.Tracks[Track].Lines[Line].Notes) do
      with FSong.Tracks[Track].Lines[Line].Notes[Note] do
        if (Duration > 0) and (NoteType in [ntNormal, ntGolden]) then
        begin
          NoteStart := Max(0, GetTimeFromBeat(StartBeat, FSong) - FOrigin);
          NoteEnd := Min(FinalClueSeconds, GetTimeFromBeat(StartBeat + Duration, FSong) - FOrigin);
          if NoteEnd <= NoteStart then Continue;
          Pitch := ChartMidiPitch(Tone, PitchOffset);
          FMelody.QueueNoteOn(Pitch, 110, NoteStart);
          FMelody.QueueNoteOff(Pitch, NoteEnd);
        end;
end;

function TPartyQuizMedia.PlayClue(const Clue: string; ElapsedMs: integer): boolean;
begin
  if Clue = FCurrentClue then Exit(true);
  if Clue = 'melody' then
  begin
    if not Assigned(FMelody) then Exit(false);
    FMelody.Play;
  end
  else
  begin
    StopAudio;
    if (Clue = 'instrumental') and FInstrumental then
      FAudioOpen := AudioPlayback.Open(FSong.Path.Append(FSong.Karaoke), nil)
    else if Clue = 'full' then
      FAudioOpen := AudioPlayback.Open(FSong.Path.Append(FSong.Audio), nil);
    if not FAudioOpen then Exit(false);
    AudioPlayback.Position := FOrigin + ElapsedMs / 1000;
    AudioPlayback.FadeIn(0.35, EnsureRange(Ini.AudioVolume, 0, 100) / 100);
  end;
  FCurrentClue := Clue;
  Result := true;
end;

procedure TPartyQuizMedia.StopAudio;
begin
  FreeAndNil(FMelody);
  if FAudioOpen then
  begin
    AudioPlayback.Close;
    FAudioOpen := false;
  end;
end;

procedure TPartyQuizMedia.PauseClue;
begin
  if FAudioOpen then AudioPlayback.Pause
  else if Assigned(FMelody) then FMelody.Pause;
end;

procedure TPartyQuizMedia.ResumeClue;
begin
  if FAudioOpen then AudioPlayback.Play
  else if (FCurrentClue = 'melody') and Assigned(FMelody) then FMelody.Play;
end;

procedure TPartyQuizMedia.HideVideo;
begin
  FVideoSkipped := true;
  if Assigned(FVideo) then FVideo.Stop;
  FVideo := nil;
end;

procedure TPartyQuizMedia.DrawVideo(Mode, ElapsedMs: integer; Revealed: boolean);
var
  Frame: TRectCoords;
  Scale, Position: double;
begin
  Scale := QuizVideoCropScale(Mode, ElapsedMs, Revealed, FVideoSkipped,
    (Ini.VideoEnabled <> 0) and Assigned(FSong.Video) and FSong.Video.IsSet);
  if Scale = 0 then Exit;
  if not Assigned(FVideo) then
  begin
    FVideo := VideoPlayback.Open(FSong.Path.Append(FSong.Video));
    if not Assigned(FVideo) then
    begin
      HideVideo;
      Exit;
    end;
    FVideo.SetWidth(800);
    FVideo.SetHeight(600);
    FVideo.SetScreenPosition(0, 0);
    FVideo.AspectCorrection := acoCrop;
    FVideo.Play;
  end;
  Frame.Left := (1 - Scale) / 2;
  Frame.Right := 1 - Frame.Left;
  Frame.Upper := Frame.Left;
  Frame.Lower := Frame.Right;
  FVideo.SetFrameRange(Frame);
  Position := Max(0, FSong.VideoGAP + FOrigin + Min(ElapsedMs, QuizSeconds * 1000) / 1000);
  FVideo.GetFrame(Position);
  FVideo.Draw;
end;

end.
