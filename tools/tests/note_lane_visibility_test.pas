program NoteLaneVisibilityTest;
{$mode Delphi}

uses {$IFDEF UNIX}cthreads,{$ENDIF} SysUtils, UMusic, UDraw, UGraphic, UGraphicClasses,
  UBeatTimer, UIni, UNote, URenderer, URenderer_OpenGL, UScreenSingController, USong;

type
  TTraceRenderer = class(TRenderer_OpenGL2)
    DrawCount: integer;
    Center: single;
    procedure DrawTexture(Texture: TTexture); override;
  end;

procedure TTraceRenderer.DrawTexture(Texture: TTexture);
begin
  Inc(DrawCount);
  Center := Texture.Y + Texture.H / 2;
end;

const
  InternalBPM = 600; // #BPM:150 stores four chart beats per musical beat.

var
  Track: TLines;

procedure AddNote(Line, Beat, Duration: integer; NoteType: TNoteType = ntNormal);
var
  I: integer;
begin
  I := Length(Track.Lines[Line].Notes);
  SetLength(Track.Lines[Line].Notes, I + 1);
  Track.Lines[Line].HighNote := I;
  Track.Lines[Line].Notes[I].StartBeat := Beat;
  Track.Lines[Line].Notes[I].Duration := Duration;
  Track.Lines[Line].Notes[I].NoteType := NoteType;
end;

procedure Expect(CurrentLine: integer; Beat, BPM: real; Expected: integer;
  const MessageText: string; ShowFreestyle: boolean = true);
var
  Actual: integer;
begin
  Track.CurrentLine := CurrentLine;
  Actual := GetVisibleNoteLine(Track, Beat, BPM, ShowFreestyle);
  if Actual <> Expected then
    raise Exception.CreateFmt('%s: expected line %d at beat %g, got %d',
      [MessageText, Expected, Beat, Actual]);
end;

procedure CheckGoldenPreviewBounds;
var
  Effect: TEffectManager;
  Bounds: RectanglePositions;
  VisibleCount: integer;
begin
  ScreenAct := 1;
  Effect := TEffectManager.Create;
  try
    Effect.SaveGoldenStarsRec(20, 100, 140, 112);
    // The next line starts at the same position with a shorter golden note.
    Effect.RecArray[0].DrawnThisFrame := false;
    Effect.SaveGoldenStarsRec(20, 100, 56, 112);
    Effect.SaveGoldenStarsRec(20, 100, 56, 112);
    VisibleCount := 0;
    for Bounds in Effect.RecArray do
      if Bounds.DrawnThisFrame then
      begin
        Inc(VisibleCount);
        if (Bounds.xBottom <> 56) or (Bounds.TotalStarCount <> 6) then
          raise Exception.Create('Golden preview retained the previous note width');
      end;
    if VisibleCount <> 1 then
      raise Exception.Create('Expected exactly one visible rectangle for the golden preview');
  finally
    Effect.Free;
  end;
end;

procedure CheckGapTracePitch;
var
  Trace: TTraceRenderer;
  NoteTexture: TTexture;
begin
  Ini := TIni(TIni.NewInstance);
  LyricsState := TLyricsState(TLyricsState.NewInstance);
  CurrentSong := TSong.Create;
  ScreenSing := TScreenSingController(TScreenSingController.NewInstance);
  Trace := TTraceRenderer(TTraceRenderer.NewInstance);
  NoteTexture := TTexture(TTexture.NewInstance);
  try
    Renderer := Trace;
    Tex_Left[1] := NoteTexture;
    Tex_Mid[1] := NoteTexture;
    Tex_Right[1] := NoteTexture;
    NotesW[0] := 1;
    NotesH[0] := 2;
    ScreenSing.Settings.InputVisible := true;
    Ini.PitchTrace := 1;
    SetLength(CurrentSong.Tracks, 1);
    CurrentSong.Tracks[0] := Track;
    CurrentSong.Tracks[0].CurrentLine := 2;
    CurrentSong.Tracks[0].Lines[2].BaseNote := 0;
    CurrentSong.Tracks[0].Lines[2].EndBeat := 297;
    CurrentSong.Tracks[0].Lines[3].BaseNote := 6;
    SetLength(Player, 1);
    SetLength(Player[0].Note, 2);
    Player[0].HighNote := 1;
    // Rendering follows the live beat even while scoring waits for late input.
    Player[0].DetectionBeat := 260;
    Player[0].DrawBeat := 275;
    Player[0].Note[0].Start := 273;
    Player[0].Note[0].Duration := 2;
    Player[0].Note[0].Tone := 6;
    Player[0].Note[0].IsGap := true;
    Player[0].Note[0].NoteType := ntNormal;
    Player[0].Note[1] := Player[0].Note[0];
    Player[0].Note[1].IsGap := false;

    SingDrawPlayerLine(0, 100, 120, 0, 0, 7.5, true, 3);
    if (Trace.DrawCount <> 3) or (Abs(Trace.Center - 100) > 0.01) then
      raise Exception.Create('Gap trace does not match the displayed phrase base pitch');
    Trace.DrawCount := 0;
    SingDrawPlayerLine(0, 100, 120, 0, 0, 7.5, true);
    if (Trace.DrawCount <> 3) or (Abs(Trace.Center - 55) > 0.01) then
      raise Exception.Create('Hidden lane no longer uses the scoring phrase base pitch');
  finally
    Tex_Left[1] := nil;
    Tex_Mid[1] := nil;
    Tex_Right[1] := nil;
    NoteTexture.FreeInstance;
    Renderer := nil;
    Trace.FreeInstance;
    ScreenSing.FreeInstance; ScreenSing := nil;
    CurrentSong.Free; CurrentSong := nil;
    LyricsState.FreeInstance; LyricsState := nil;
    Ini.FreeInstance; Ini := nil;
    SetLength(Player, 0);
  end;
end;

begin
  SetLength(Track.Lines, 6);
  Track.High := High(Track.Lines);
  AddNote(0, 100, 41);
  AddNote(1, 199, 18);
  AddNote(2, 267, 30, ntGolden);
  AddNote(3, 397, 15);
  AddNote(3, 502, 20);
  Track.Lines[4].HighNote := -1;
  AddNote(5, 620, 10, ntFreestyle);

  Expect(0, 59, InternalBPM, -1, 'intro before preview is empty');
  Expect(0, 60, InternalBPM, 0, 'first notes appear during preview');
  Expect(0, 157, InternalBPM, 0, 'three-beat hidden interval would blink before the break');
  Expect(1, 157, InternalBPM, 1, 'the same short gap after the break stays visible');
  Expect(2, 219, InternalBPM, 2, 'early break in the 50-beat pause keeps the lane visible');
  Expect(1, 225, InternalBPM, 1, 'late break keeps the previous line visible during its hold');
  Expect(1, 227, InternalBPM, 2, 'preview selects the next line from actual note time');
  Expect(2, 311, InternalBPM, 2, 'golden line stays visible through its hold');
  Expect(2, 312, InternalBPM, -1, 'long gap hides the lane after the hold');
  Expect(2, 356, InternalBPM, -1, 'lane stays hidden until the following preview');
  Expect(2, 357, InternalBPM, 3, 'late break previews new notes without old golden notes');
  Expect(3, 440, InternalBPM, -1, 'long pause within a line hides the lane');
  Expect(3, 462, InternalBPM, 3, 'preview resumes within the same line');
  Expect(3, 580, InternalBPM, 5, 'preview can skip an empty lyric line');
  Expect(4, 580, InternalBPM, -1, 'fully hidden freestyle does not show a lane', false);
  Expect(5, 645, InternalBPM, -1, 'outro is empty once hold ends');

  // At a slower tempo the same three chart beats last one second.
  Expect(0, 157, 180, -1, 'one-second blank between hold and preview can be hidden');
  CheckGoldenPreviewBounds;
  CheckGapTracePitch;
  WriteLn('PASS: note lanes follow actual notes across early and late breaks, avoid blinks, and hide in long gaps');
  WriteLn('PASS: golden previews use the displayed note bounds and star count');
  WriteLn('PASS: gap traces use the displayed phrase pitch without drawing scored bars');
end.
