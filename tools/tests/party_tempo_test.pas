program party_tempo_test;

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

uses {$IFDEF UNIX}cthreads, cwstring,{$ENDIF} Math, SysUtils, SDL2, UIni, UMusic, UPath,
  UPathUtils, UPlatform, UAudioDecoder_FFmpeg, UAudioPlayback_SDL, UPartyCheer, UPartyTempo, UPartyTempoStream;

const
  SourceLength = 30;

type
  TToneSource = class(TAudioSourceStream)
  private
    FPosition: integer;
    FFormat: TAudioFormatInfo;
  protected
    function GetLength: real; override;
    function GetPosition: real; override;
    procedure SetPosition(Time: real); override;
    function GetLoop: boolean; override;
    procedure SetLoop(Enabled: boolean); override;
    function IsEOF: boolean; override;
    function IsError: boolean; override;
  public
    constructor Create(SampleRate, Channels: integer);
    destructor Destroy; override;
    procedure Close; override;
    function GetAudioFormatInfo: TAudioFormatInfo; override;
    function ReadData(Buffer: PByte; BufferSize: integer): integer; override;
  end;

procedure Check(Condition: boolean; const Context: string);
begin
  if not Condition then raise Exception.Create(Context);
end;

constructor TToneSource.Create(SampleRate, Channels: integer);
begin
  inherited Create;
  FFormat := TAudioFormatInfo.Create(Channels, SampleRate, asfS16);
end;

destructor TToneSource.Destroy;
begin
  Close;
  inherited Destroy;
end;

procedure TToneSource.Close;
begin
  FreeAndNil(FFormat);
end;

function TToneSource.GetAudioFormatInfo: TAudioFormatInfo;
begin
  Result := FFormat;
end;

function TToneSource.GetLength: real;
begin
  Result := SourceLength;
end;

function TToneSource.GetPosition: real;
begin
  Result := FPosition / FFormat.SampleRate;
end;

procedure TToneSource.SetPosition(Time: real);
begin
  FPosition := Round(Time * FFormat.SampleRate);
end;

function TToneSource.GetLoop: boolean;
begin
  Result := false;
end;

procedure TToneSource.SetLoop(Enabled: boolean);
begin
end;

function TToneSource.IsEOF: boolean;
begin
  Result := FPosition >= Round(SourceLength * FFormat.SampleRate);
end;

function TToneSource.IsError: boolean;
begin
  Result := false;
end;

function TToneSource.ReadData(Buffer: PByte; BufferSize: integer): integer;
var
  Count, I: integer;
  Sample: PSmallInt;
begin
  Count := Min(BufferSize div FFormat.FrameSize, Round(SourceLength * FFormat.SampleRate) - FPosition);
  for I := 0 to Count - 1 do
  begin
    Sample := PSmallInt(Buffer + I * FFormat.FrameSize);
    if FFormat.Channels = 2 then
    begin
      Sample^ := 0;
      Inc(Sample);
    end;
    Sample^ := Round(20000 * Sin(2 * Pi * 440 * (FPosition + I) / FFormat.SampleRate));
  end;
  Inc(FPosition, Count);
  Result := Count * FFormat.FrameSize;
end;

procedure TestRate(Faster: boolean; SampleRate, Channels: integer; KeyChange: boolean = false);
var
  Plan: TPartyTempo;
  Stream: TPartyTempoStream;
  Block: array[0..1033] of SmallInt;
  Frames, I, Position, Seconds, Crossings, Index: integer;
  SongFrame: int64;
  Previous: SmallInt;
  PlaybackLength, Before: real;
begin
  Plan := PlanPartyTempo(0, SourceLength, 0, Faster);
  if KeyChange then
  begin
    Plan.KeyEnd := Plan.Start + 15;
    Plan.Rate := 1;
  end;
  Check(Plan.Active and (Plan.Start = 5), 'Playable start');
  Check(Plan.Status(0, Seconds) = 1, 'Warning is already visible');
  Check(Seconds = 5, 'Five real seconds of warning');
  Check(Plan.Status(Plan.ToSong(8), Seconds) = 2, 'Variation active');
  Check(Seconds = 12, 'Variation countdown follows playback time');
  Check(Plan.Status(Plan.ToSong(20.001), Seconds) = 0, 'Back to normal after 15 seconds');
  Check(Abs(Plan.ToPlayback(Plan.ToSong(11)) - 11) < 0.00001, 'Clock round trip');
  Check(Abs(Plan.ShiftSongTime(Plan.ToSong(Plan.Start + 0.04), -0.09) - (Plan.Start - 0.05)) < 0.00001,
    'Capture delay walks across the beginning in real seconds');
  Check(Abs(Plan.ShiftSongTime(Plan.ToSong(Plan.Start + PartyTempoDuration + 0.04), -0.09) -
    Plan.ToSong(Plan.Start + PartyTempoDuration - 0.05)) < 0.00001,
    'Capture delay walks across the return to normal in real seconds');
  Check(Plan.CaptureCenterUs(Plan.Start, Plan.Start - 0.01, Plan.ToSong(Plan.Start + 0.1), 30000) =
    Round((Plan.Start + 0.02) * 1000000), 'Physical window fits inside a note across tempo entry');
  Check(Plan.CaptureCenterUs(Plan.ToSong(Plan.Start + PartyTempoDuration),
    Plan.ToSong(Plan.Start + PartyTempoDuration - 0.1), Plan.ToSong(Plan.Start + PartyTempoDuration + 0.01),
    30000) = Round((Plan.Start + PartyTempoDuration - 0.02) * 1000000),
    'Physical window fits inside a note across tempo exit');
  Stream := TPartyTempoStream.Create(TToneSource.Create(SampleRate, Channels), Plan);
  try
    Check(Abs(Stream.Length - (SourceLength + 15 * (1 - Plan.Rate))) < 0.00001, 'Adjusted duration');
    Position := 0;
    Previous := 0;
    Crossings := 0;
    repeat
      Frames := Stream.ReadData(@Block[0], SizeOf(Block)) div (SizeOf(SmallInt) * Channels);
      for I := 0 to Frames - 1 do
      begin
        Index := I * Channels + Channels - 1;
        if (Position >= 7 * SampleRate) and (Position < 18 * SampleRate) and
           (Previous <= 0) and (Block[Index] > 0) then Inc(Crossings);
        Previous := Block[Index];
        if Position >= 21 * SampleRate then
        begin
          SongFrame := Round(Plan.ToSong(Position / SampleRate) * SampleRate);
          Check(Block[Index] = Round(20000 * Sin(2 * Pi * 440 * SongFrame / SampleRate)),
            'Normal-speed PCM resumes from the mapped song position');
        end;
        Inc(Position);
      end;
    until Frames = 0;
    Check(Stream.EOF, 'Decoder drained');
    PlaybackLength := Position / SampleRate;
    Check(Abs(PlaybackLength - Stream.Length) <= 1 / SampleRate, 'PCM length agrees with clock');
    if KeyChange then
      Check(Abs(Crossings / 11 - 493.88) < 4, 'A4 moves up two semitones')
    else Check(Abs(Crossings / 11 - 440) < 3, 'Frequency remains close to 440 Hz');
    Stream.Position := Plan.ToPlayback(15);
    Before := Stream.Position;
    Check(Stream.Position = Before, 'No time advance while reads are paused');
    Frames := Stream.ReadData(@Block[0], SizeOf(Block)) div (SizeOf(SmallInt) * Channels);
    Check(Frames = Length(Block) div Channels, 'Seek inside variation resumes playback');
    Check(Abs(Stream.Position - Before - Frames / SampleRate) < 0.00001, 'Resume advances by output samples');
    Stream.Position := Plan.ToPlayback(27);
    Check(Stream.ReadData(@Block[0], SizeOf(Block)) = SizeOf(Block), 'Seek beyond variation resumes normally');
  finally
    Stream.Free;
  end;
end;

procedure TestDecodedPlayback;
var
  Player: IAudioPlayback;
  Plan: TPartyTempo;
  Marked, Before: real;
  I: integer;
  SawFast, SawSlow: boolean;
  CaptureRate: double;

  procedure WaitForSongTime(Expected: real; Timeout: cardinal = 2000);
  var Actual: real;
    Deadline: cardinal;
  begin
    Deadline := SDL_GetTicks + Timeout;
    repeat
      SDL_Delay(5);
      Actual := Player.Position;
    until (Actual >= Expected) or (SDL_GetTicks >= Deadline);
    Check((Actual >= Expected) and (Actual <= Expected + 0.15),
      'Decoded playback reaches the expected chart position');
  end;

begin
  Check(SDL_Init(0) = 0, 'SDL init');
    Platform.Init;
    Check(Platform.GetGameUserPath.GetAbsolutePath.RemovePathDelim.Equals(
      Path(ExtractFilePath(ParamStr(0))).GetAbsolutePath.RemovePathDelim), 'test requires isolated portable profile');
  Ini := TIni(TIni.NewInstance);
  Ini.AudioVolume := 100;
  SoundPath := Path(ExtractFilePath(ParamStr(1)));
  InitializeSound;
  Player := AudioPlayback;
  Check(Assigned(Player) and (Player.GetName = 'SDL_Playback'), 'SDL output opened');
  try
    if ParamCount = 3 then
    begin
      CaptureRate := StrToInt(ParamStr(3)) / 100;
      RandSeed := 1;
      for I := 1 to 32 do
      begin
        Check(Player.Open(Path(ParamStr(1)), nil, nil, nil, true, 0, SourceLength), 'capture PCM opens');
        Plan := Player.TempoPlan;
        if Abs(Plan.Rate - CaptureRate) < 0.001 then Break;
      end;
      Check(Abs(Plan.Rate - CaptureRate) < 0.001, 'capture uses the requested tempo');
      Player.Position := Plan.ToSong(Plan.Start + 3);
      Player.Play;
      WaitForSongTime(Plan.ToSong(Plan.Start + 5.5), 5000);
      Check(Plan.RateAt(Player.Position) = Plan.Rate, 'capture remains inside the variation');
      Player.Close;
      Exit;
    end;
    Check(Player.Open(Path(ParamStr(1)), nil, nil, nil, true, 6, 10, true), 'key change opens');
    Plan := Player.TempoPlan;
    Check(Plan.Active and (Plan.Duration = 4) and (Plan.Rate = 1), 'one phrase at normal speed');
    Player.Position := 7;
    Player.Play;
    WaitForSongTime(7.1);
    Player.Pause;
    Before := Player.Position;
    SDL_Delay(80);
    Check(Abs(Player.Position - Before) < 0.06, 'pause keeps shifted position');
    Player.Play;
    WaitForSongTime(Before + 0.15);
    Player.Close;
    Check(Player.Open(Path(ParamStr(1)), nil), 'normal PCM opens');
    Plan := Player.TempoPlan;
    Check(not Plan.Active, 'default open has no tempo processing');
    Check(Abs(Player.Length - SourceLength) < 0.001, 'normal duration');
    SawFast := false;
    SawSlow := false;
    RandSeed := 1;
    for I := 1 to 32 do
    begin
      Check(Player.Open(Path(ParamStr(1)), nil, nil, nil, true, 0, SourceLength), 'speed PCM opens');
      Plan := Player.TempoPlan;
      Check(Plan.Active, 'long decoded chart gets a tempo section');
      if ((Plan.Rate > 1) and SawFast) or ((Plan.Rate < 1) and SawSlow) then Continue;
      SawFast := SawFast or (Plan.Rate > 1);
      SawSlow := SawSlow or (Plan.Rate < 1);
      Check(Abs(Player.Length - SourceLength) < 0.001, 'decoded length remains in song time');
      Player.Position := Plan.Start - 0.2;
      Player.Play;
      WaitForSongTime(Plan.ToSong(Plan.Start + 0.15));
      Check(Plan.RateAt(Player.Position) = Plan.Rate, 'Decoded clock crosses into variation');
      Player.Pause;
      Before := Player.Position;
      SDL_Delay(80);
      Check(Abs(Player.Position - Before) < 0.06, 'pause keeps decoded clock near its previous time');
      Marked := Plan.ToSong(Plan.Start + PartyTempoDuration);
      Player.Position := Plan.ToSong(Plan.Start + PartyTempoDuration - 0.2);
      Player.Play;
      WaitForSongTime(Marked + 0.1);
      Check(Plan.RateAt(Player.Position) = 1, 'decoded clock returns to normal speed');
      Player.Close;
      if SawFast and SawSlow then Break;
    end;
    Check(SawFast and SawSlow, 'decoded playback exercises both tempo directions');
    Check(Player.Open(Path(ParamStr(1)), nil, nil, nil, true, 0, 0), 'PCM opens without a sung window');
    Check(not Player.TempoPlan.Active, 'no sung window leaves a normal performance');
    Check(Player.Open(Path(ParamStr(1)), nil, nil, nil, true, 0, 12), 'clipped PCM opens');
    Plan := Player.TempoPlan;
    Check(not Plan.Active, 'explicit finish prevents a change from extending past a clip');
    Check(Player.Open(Path(ParamStr(2)), nil, nil, nil, true, 0, SourceLength), 'short PCM opens');
    Plan := Player.TempoPlan;
    Check(not Plan.Active, 'actual decoder length prevents a change in a short file');
    Check(Player.Open(Path(ParamStr(1)), Path(ParamStr(1) + '.missing'), nil, nil, true, 0, SourceLength),
      'main mix still opens with a missing karaoke mix');
    Check(not Player.TempoPlan.Active, 'missing karaoke mix falls back to normal speed');
  finally
    Player := nil;
    FinalizeMedia;
    Ini.Free;
    SDL_Quit;
  end;
end;

procedure TestSungWindows;
var
  Notes: TPartyCheerSpans;
  Chart: TPartyCheerScore;
  First, Last: real;
  Plan: TPartyTempo;
  I: integer;
begin
  SetLength(Notes, 1);
  Notes[0].First := 30;
  Notes[0].Last := 38.6;
  First := 0;
  Last := 90;
  Check(not SelectPartyTempoWindow(Notes, First, Last),
    'reject a passage that covers only the slower variation');

  SetLength(Notes, 4);
  Notes[0].First := 1;
  Notes[0].Last := 2;
  Notes[1].First := 39;
  Notes[1].Last := 39.5;
  Notes[2] := Notes[1]; // A second singer does not fill the gap.
  Notes[3].First := 51;
  Notes[3].Last := 52;
  First := 0;
  Last := 90;
  Check(not SelectPartyTempoWindow(Notes, First, Last), 'skip long breaks and isolated notes');
  Chart.Start(Notes, First, Last, 1);
  Check(not SungTempoWindow(Chart, 39, 52), 'skip key phrase spanning a long rest');

  Notes[1].First := 39.23;
  Notes[1].Last := 44;
  Notes[3].First := 46;
  Chart.Start(Notes, First, Last, 1);
  Check(SungTempoWindow(Chart, 39, 52), 'allow key phrase with breathing room');
  Last := 54;
  Check(not SelectPartyTempoWindow(Notes, First, Last), 'respect shortened round end');
  Notes[2] := Notes[1];
  for I := 1 to 20 do
  begin
    First := 0;
    Last := 90;
    Check(SelectPartyTempoWindow(Notes, First, Last), 'find sung section after instrumental');
    Plan := PlanPartyTempo(First, Last, Random, Odd(I));
    Check(Plan.Active and (Abs(Plan.Start - 39.23) < 0.00001), 'anchor both directions to sung onset');
    Plan := PlanPartyTempo(First, 55, 0, Odd(I));
    Check(not Plan.Active, 'shorter decoder cannot move variation into the break');
  end;
end;

var
  Short: TPartyTempo;
begin
  if ParamCount < 3 then
  begin
    TestSungWindows;
    Short := PlanPartyTempo(0, 20, 0, true);
    Check(not Short.Active, 'Short songs do not schedule a variation');
    TestRate(true, 48000, 2, true);
    TestRate(true, 8000, 1);
    TestRate(false, 48000, 2);
    WriteLn('Party tempo pitch, seeks, duration and microphone timeline passed');
  end;
  if ParamCount >= 2 then
  begin
    TestDecodedPlayback;
    if ParamCount = 2 then
      WriteLn('FFmpeg/SDL dummy playback, pause, boundaries and normal-speed fallback passed');
  end;
end.
