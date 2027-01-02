program BackgroundVideoTest;
{$mode Delphi}
uses {$IFDEF UNIX}cthreads,{$ENDIF} SysUtils, SDL2, UIni, UPath, URenderer,
  UVideo, UVideoHWDecode, UMusic, UMediaCore_FFmpeg, UGraphic, UDisplayRoles, UScreenSingController;

type
  TTestScreen = class(TScreenSingController);
  TCaptureTexture = class(TTexture)
    procedure UpdateData(Data: PByte; Width, Height: word; PixelsPerRow: integer; Typ: TTextureType); override;
    procedure Release; override;
  end;
  TCaptureRenderer = class(TRenderer)
    constructor Create;
    procedure DrawTexture(Texture: TTexture); override;
    procedure DrawQuads(QuadList: TQuadList); override;
    procedure SetScissorRect(X, Y: integer; W, H: cardinal); override;
    procedure SetScissorTest(Scissor: boolean); override;
    function LoadTexture(Data: PByte; W, H: integer; const Identifier: IPath;
      Typ: TTextureType; UseMipmaps: boolean): TTexture; override;
  end;
var
  Owner: TThreadID;
  Updates, Red, Green, Blue, Draws: integer;
  Screen: TTestScreen;
  V: IVideo;
  P: IVideoPlayback;
  I, BeforePause: integer;
  Start: cardinal;

procedure Check(Value: boolean; const Msg: string);
begin
  if not Value then raise Exception.Create(Msg);
end;
procedure TCaptureTexture.Release;
begin end;
procedure TCaptureTexture.UpdateData(Data: PByte; Width, Height: word;
  PixelsPerRow: integer; Typ: TTextureType);
begin
  Check(SDL_ThreadID = Owner, 'texture upload left the main thread');
  Red := Data[0]; Green := Data[1]; Blue := Data[2]; Inc(Updates);
end;
constructor TCaptureRenderer.Create;
begin inherited; fMaxTextureSize := 4096; end;
function TCaptureRenderer.LoadTexture(Data: PByte; W, H: integer;
  const Identifier: IPath; Typ: TTextureType; UseMipmaps: boolean): TTexture;
begin Result := TCaptureTexture.Create(Identifier); end;

procedure TCaptureRenderer.DrawTexture(Texture: TTexture);
begin Inc(Draws); end;
procedure TCaptureRenderer.DrawQuads(QuadList: TQuadList);
begin end;
procedure TCaptureRenderer.SetScissorRect(X, Y: integer; W, H: cardinal);
begin end;
procedure TCaptureRenderer.SetScissorTest(Scissor: boolean);
begin end;

procedure AwaitColor(Time: double; Color: integer);
var Deadline: cardinal; Match: boolean;
begin
  Deadline := SDL_GetTicks + 2000;
  repeat
    V.GetFrame(Time);
    Match := ((Color = 0) and (Red > 200) and (Green < 40) and (Blue < 40)) or
      ((Color = 1) and (Green > 200) and (Red < 40) and (Blue < 40)) or
      ((Color = 2) and (Blue > 200) and (Green < 40) and (Red < 40));
    if Match then Exit;
    SDL_Delay(2);
  until SDL_GetTicks >= Deadline;
  raise Exception.Create('Expected color was not delivered at ' + FloatToStr(Time));
end;

procedure CheckFrameBudget;
var
  Budget: THWFrameBudget;
  N: integer;
begin
  Budget.Misses := 0;
  for N := 1 to 30 do
    Check(not Budget.TooSlow(80000, 1/30, false), 'slow prefetch triggered fallback');
  for N := 1 to 30 do
    Check(not Budget.TooSlow(33000, 1/30, true), 'fast decode triggered fallback');
  Check(not Budget.TooSlow(500000, 1/30, true), 'single stall triggered fallback');
  Check(not Budget.TooSlow(10000, 1/30, false), 'recovery triggered fallback');
  for N := 1 to 7 do
    Check(not Budget.TooSlow(80000, 1/30, true), 'early software switch');
  Check(Budget.TooSlow(80000, 1/30, true), '12.5 fps missed a 30 fps target without fallback');

  Check(Abs(VideoFrameDuration(0, 0) - 0.04) < 1e-8, 'unknown rate');
  Check(Abs(VideoFrameDuration(60000, 1001) - 1001/60000) < 1e-8, '59.94 fps');
  Check(Abs(VideoFrameDuration(120, 1) - 1/120) < 1e-8, '120 fps');
  Check(Abs(VideoFrameDuration(25000, 1) - 0.04) < 1e-8, 'inflated DivX rate');
  Budget.Misses := 0;
  for N := 1 to 7 do
    Check(not Budget.TooSlow(30000, VideoFrameDuration(60, 1), true), 'early switch at 60 fps');
  Check(Budget.TooSlow(30000, VideoFrameDuration(60, 1), true), 'missed 60 fps deadline');
end;

begin
  CheckFrameBudget;
  SDL_Init(0); Owner := SDL_ThreadID;
  Ini := TIni(TIni.NewInstance);
  Renderer := TCaptureRenderer.Create;
  RenderW := 800; RenderH := 600;
  VertexW := 1; VertexH := 1;
  InitializeVideo; P := VideoPlayback;
  for I := 1 to 5 do
  begin
    Red := 0; Green := 0; Blue := 0;
    V := P.Open(Path(ParamStr(1))); Check(V <> nil, 'fixture did not open');
    V.Play; AwaitColor(0.2, 0);
    V.Pause; BeforePause := Updates;
    V.GetFrame(1.2); SDL_Delay(20); V.GetFrame(1.2);
    Check(Updates = BeforePause, 'paused video uploaded a frame');
    V.Pause;
    Screen := TTestScreen(TTestScreen.NewInstance);
    try
      Screen.fCurrentVideo := V;
      Draws := 0;
      Screen.DrawDisplayRole(drVideo);
      Check(Draws = 1, 'initial song frame missing');
      // Resume after the audio advanced while the song video was hidden.
      Screen.ResumeVideoAt(1.2);
      Screen.DrawCurrentVideo;
      Screen.DrawDisplayRole(drVideo);
      Check(Draws = 1, 'old texture drawn after returning to video');
      AwaitColor(1.2, 1);
      Screen.DrawDisplayRole(drVideo);
      Check(Draws = 2, 'new frame missing after returning to video');
      // A paused camera/video toggle needs one fresh frame, then holds it.
      V.Pause;
      Screen.ResumeVideoAt(0.2);
      Screen.DrawDisplayRole(drVideo);
      Check(Draws = 2, 'old texture drawn during paused return');
      AwaitColor(0.2, 0);
      Screen.DrawDisplayRole(drVideo);
      Check(Draws = 3, 'missing paused return frame');
      BeforePause := Updates;
      V.GetFrame(1.2); SDL_Delay(20); V.GetFrame(1.2);
      Check(Updates = BeforePause, 'paused return kept advancing');
      V.Pause;
      V.Position := 2.2;
      Screen.DrawDisplayRole(drVideo);
      Check(Draws = 4, 'ordinary seek should still hold its last frame');
    finally
      Screen.fCurrentVideo := nil;
      Screen.FreeInstance;
    end;
    // Replace pending seeks before decoding catches up; only the last wins.
    V.SetPosition(0.2); V.SetPosition(2.2); AwaitColor(2.2, 2);
    V.SetPosition(0.2); AwaitColor(0.2, 0);
    V.GetFrame(1.2); AwaitColor(1.2, 1);
    V.GetFrame(2.2); AwaitColor(2.2, 2);
    V.Loop := true;
    // Drain EOF and allow the asynchronous rewind to deliver a new red frame.
    Start := SDL_GetTicks;
    repeat V.GetFrame(3.2); SDL_Delay(2);
    until (Red > 200) or (SDL_GetTicks - Start > 2000);
    Check(Red > 200, 'loop did not restart');
    Start := SDL_GetTicks; V := nil;
    Check(SDL_GetTicks - Start < 2000, 'decoder close did not join promptly');
  end;
  V := P.Open(Path(ParamStr(2))); Check(V <> nil, 'slow fixture did not open');
  V.SetPosition(2.1); AwaitColor(2.1, 2); V.Loop := true;
  // An exhausted queue must not truncate the final frame's display interval.
  for I := 1 to 25 do
  begin
    V.GetFrame(2.2); SDL_Delay(2);
    Check(Blue > 200, 'loop restarted before the final frame duration elapsed');
  end;
  Start := SDL_GetTicks;
  repeat V.GetFrame(3.0); SDL_Delay(2);
  until (Red > 200) or (SDL_GetTicks - Start > 2000);
  Check(Red > 200, 'loop did not restart after final-frame duration');
  V := nil;
  WriteLn('PASS: resumed video, main-thread uploads, pause, seek generations, backward seek, EOF loop, final-frame duration and repeated close');
  P := nil; Renderer.Free; Renderer := nil;
end.
