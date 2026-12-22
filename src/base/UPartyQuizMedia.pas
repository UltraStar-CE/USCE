unit UPartyQuizMedia;

{$mode delphi}{$H+}

interface

uses
  UMusic, USong, UPath, UTime, MidiOut;

type
  TQuizMix = record
    Synth, Backing, Full: single;
  end;

  TQuizAudioClock = class(TSyncSource)
    Origin: double;
    StartedAt: Int64;
    function GetClock: real; override;
  end;

  TPartyQuizMedia = class
  private
    FSong: TSong;
    FMelody: TMidiOutput;
    FVideo: IVideo;
    FClock: TQuizAudioClock;
    FOrigin: double;
    FMelodyTrack, FPitchOffset: integer;
    FInstrumental: boolean;
    FAudioOpen, FAudioStarted, FVideoSkipped: boolean;
    FLastMix: TQuizMix;
    procedure SeekMelody(Seconds: double);
    procedure ApplyClueMix(ElapsedMs: integer);
  public
    destructor Destroy; override;
    function Prepare(const Filename: IPath; AllowInstrumental: boolean): boolean;
    function PlayClue(StartedAt: QWord): boolean;
    procedure PauseClue;
    procedure ResumeClue(StartedAt: QWord; ElapsedMs: integer);
    procedure StopAudio;
    procedure HideVideo;
    procedure DrawCurrentVideo;
    procedure DrawVideo(Mode, ElapsedMs: integer; Revealed: boolean; Width, Height: integer);
    property Song: TSong read FSong;
    property HasInstrumental: boolean read FInstrumental;
  end;

function FindQuizMelody(const Tracks: array of TLines; out Track, FirstBeat, PitchOffset: integer): boolean;
function QuizVideoCropScale(Mode, ElapsedMs: integer; Revealed, Skipped, HasVideo: boolean): double;
function QuizAudioMix(ElapsedMs: integer; HasBacking: boolean): TQuizMix;

implementation

uses
  Math, SysUtils, UIni, UNote;

const
  QuizSeconds = 60;
  FinalClueSeconds = 30;
  BackingClueSeconds = 15;
  MixFadeSeconds = 5;

function TQuizAudioClock.GetClock: real;
begin
  Result := Origin + Max(Int64(0), Int64(GetTickCount64) -
    InterlockedCompareExchange64(StartedAt, 0, 0)) / 1000;
end;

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
    Progress := EnsureRange(ElapsedMs / (QuizSeconds * 1000), 0, 1);
    Result := 1 / (1 + 9 * Sqr(1 - Progress));
  end;
end;

function QuizAudioMix(ElapsedMs: integer; HasBacking: boolean): TQuizMix;
var
  ClueTime, FirstMix, FinalMix, Ending: single;
begin
  ClueTime := ElapsedMs / 1000;
  FinalMix := EnsureRange((ClueTime - FinalClueSeconds) / MixFadeSeconds, 0, 1);
  // Fade out near the deadline without moving the audio off the quiz clock.
  Ending := EnsureRange((QuizSeconds - ClueTime) / 0.6, 0, 1);
  if HasBacking then
    FirstMix := EnsureRange((ClueTime - BackingClueSeconds) / MixFadeSeconds, 0, 1)
  else FirstMix := FinalMix;
  Result.Synth := (1 - FirstMix) * EnsureRange(ClueTime / 0.2, 0, 1);
  Result.Full := FinalMix * Ending;
  if HasBacking then Result.Backing := FirstMix * (1 - FinalMix) * Ending
  else Result.Backing := 0;
end;

function TPartyQuizMedia.Prepare(const Filename: IPath; AllowInstrumental: boolean): boolean;
var
  FirstBeat: integer;
  BackingPath: IPath;
begin
  Result := false;
  StopAudio;
  HideVideo;
  FVideoSkipped := false;
  FInstrumental := false;
  FreeAndNil(FSong);
  FSong := TSong.Create(Filename);
  if not FSong.Analyse then Exit;
  if not FSong.LoadSong(false, false) then Exit;
  if not FindQuizMelody(FSong.Tracks, FMelodyTrack, FirstBeat, FPitchOffset) then Exit;
  FOrigin := Max(0, GetTimeFromBeat(FirstBeat, FSong));

  if not Assigned(FSong.Audio) then Exit;
  BackingPath := nil;
  if AllowInstrumental and Assigned(FSong.Karaoke) and FSong.Karaoke.IsSet and
     AudioPlayback.Open(FSong.Path.Append(FSong.Karaoke), nil) then
  begin
    if AudioPlayback.Length >= FOrigin + FinalClueSeconds + MixFadeSeconds then
      BackingPath := FSong.Path.Append(FSong.Karaoke);
    AudioPlayback.Close;
  end;
  FAudioOpen := AudioPlayback.Open(FSong.Path.Append(FSong.Audio), BackingPath);
  if not FAudioOpen then Exit;
  if AudioPlayback.Length < FOrigin + QuizSeconds then
  begin
    StopAudio;
    Exit;
  end;
  FInstrumental := AudioPlayback.HasInstrumentalTrack;
  FMelody := TMidiOutput.Create(nil);
  if not FMelody.Open then
  begin
    StopAudio;
    Exit;
  end;
  SeekMelody(0);
  Result := true;
end;

procedure TPartyQuizMedia.SeekMelody(Seconds: double);
var
  Line, Note, Pitch: integer;
  NoteStart, NoteEnd, SynthEnd: double;
begin
  // A synth seek clears its queue. Requeue the remaining notes, including a
  // note already in progress at the point where the clue restarts.
  FMelody.SetPosition(Seconds);
  if FInstrumental then SynthEnd := BackingClueSeconds + MixFadeSeconds
  else SynthEnd := FinalClueSeconds + MixFadeSeconds;
  if Seconds >= SynthEnd then Exit;
  for Line := 0 to High(FSong.Tracks[FMelodyTrack].Lines) do
    for Note := 0 to High(FSong.Tracks[FMelodyTrack].Lines[Line].Notes) do
      with FSong.Tracks[FMelodyTrack].Lines[Line].Notes[Note] do
        if (Duration > 0) and (NoteType in [ntNormal, ntGolden]) then
        begin
          NoteStart := Max(Seconds, GetTimeFromBeat(StartBeat, FSong) - FOrigin);
          NoteEnd := Min(SynthEnd, GetTimeFromBeat(StartBeat + Duration, FSong) - FOrigin);
          if NoteEnd <= NoteStart then Continue;
          Pitch := ChartMidiPitch(Tone, FPitchOffset);
          FMelody.QueueNoteOn(Pitch, 110, NoteStart);
          FMelody.QueueNoteOff(Pitch, NoteEnd);
        end;
end;

procedure TPartyQuizMedia.ApplyClueMix(ElapsedMs: integer);
var
  Mix: TQuizMix;
  Music: single;
begin
  Mix := QuizAudioMix(ElapsedMs, FInstrumental);
  if not FAudioStarted or (Mix.Synth <> FLastMix.Synth) then
    FMelody.SetVolume(Sqrt(Mix.Synth) * EnsureRange(Ini.SfxVolume, 0, 100) / 100);
  if not FAudioStarted or (Mix.Backing <> FLastMix.Backing) or (Mix.Full <> FLastMix.Full) then
  begin
    Music := Mix.Full + Mix.Backing;
    // Both tracks are already open and share the same playback clock.
    // Adjust the balance and total gain as the clues overlap.
    if Music > 0 then AudioPlayback.SetVocalsBalance(Mix.Full / Music);
    AudioPlayback.SetVolume(Music * EnsureRange(Ini.AudioVolume, 0, 100) / 100);
  end;
  FLastMix := Mix;
end;

function TPartyQuizMedia.PlayClue(StartedAt: QWord): boolean;
begin
  if not FAudioOpen or not Assigned(FMelody) then Exit(false);
  ApplyClueMix(Min(QWord(QuizSeconds * 1000), GetTickCount64 - StartedAt));
  if not FAudioStarted then
  begin
    FClock := TQuizAudioClock.Create;
    FClock.Origin := FOrigin;
    InterlockedExchange64(FClock.StartedAt, StartedAt);
    AudioPlayback.Position := FClock.GetClock;
    AudioPlayback.SetSyncSource(FClock);
    FMelody.Play;
    AudioPlayback.Play;
    FAudioStarted := true;
  end;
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
  FAudioStarted := false;
  FreeAndNil(FClock);
end;

procedure TPartyQuizMedia.PauseClue;
begin
  if FAudioStarted then AudioPlayback.Pause;
  if Assigned(FMelody) then FMelody.Pause;
end;

procedure TPartyQuizMedia.ResumeClue(StartedAt: QWord; ElapsedMs: integer);
var
  Seconds: double;
begin
  if not FAudioStarted then Exit;
  Seconds := ElapsedMs / 1000;
  SeekMelody(Seconds);
  InterlockedExchange64(FClock.StartedAt, StartedAt);
  AudioPlayback.Position := FOrigin + Seconds;
  if Assigned(FVideo) then FVideo.Position := Max(0, FSong.VideoGAP + FOrigin + Seconds);
  ApplyClueMix(ElapsedMs);
  FMelody.Play;
  AudioPlayback.Play;
end;

procedure TPartyQuizMedia.HideVideo;
begin
  FVideoSkipped := true;
  if Assigned(FVideo) then FVideo.Stop;
  FVideo := nil;
end;

procedure TPartyQuizMedia.DrawVideo(Mode, ElapsedMs: integer; Revealed: boolean; Width, Height: integer);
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
    FVideo.SetWidth(Width);
    FVideo.SetHeight(Height);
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
  DrawCurrentVideo;
end;

procedure TPartyQuizMedia.DrawCurrentVideo;
begin
  if Assigned(FVideo) then FVideo.Draw;
end;

end.
