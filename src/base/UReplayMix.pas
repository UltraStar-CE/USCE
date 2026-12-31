unit UReplayMix;

{$mode delphi}

interface

uses Classes, SysUtils, UPath, UReplayPCM;

type
  TReplayMix = class(TThread)
  private
    FBacking, FOriginal: IPath;
    FVoice: TVoiceMix;
    function Render(const FileName: IPath): boolean;
  protected
    procedure Execute; override;
  public
    Wave: TBytes;
    constructor Create(const Instrumental, Original: IPath; const Take: TVoiceMix);
    function Save: UTF8String;
  end;

implementation

uses Math, UMusic, UAudioConverter, UPlatform;

const
  HeaderSize = 44;

constructor TReplayMix.Create(const Instrumental, Original: IPath; const Take: TVoiceMix);
begin
  inherited Create(true);
  FBacking := Instrumental;
  FOriginal := Original;
  FVoice := Take;
  Start;
end;

procedure TReplayMix.Execute;
begin
  try
    try
      if Assigned(FBacking) and FBacking.IsFile then
      begin
        try
          if Render(FBacking) then Exit;
        except
          // The optional instrumental may be missing or unreadable.
          on E: Exception do Wave := nil;
        end;
      end;
      if not Terminated and Render(FOriginal) then Exit;
      Wave := nil;
    except
      Wave := nil;
    end;
  finally
    FVoice := nil;
  end;
end;

function TReplayMix.Render(const FileName: IPath): boolean;
const
  // Stereo, signed 16-bit little-endian PCM. Sizes and rate are filled below.
  Header: RawByteString = 'RIFF    WAVEfmt '#16#0#0#0#1#0#2#0'        '#4#0#16#0'data    ';
var
  Decoder: TAudioDecodeStream;
  Converter: TAudioConverter_SDL;
  Src, Dst: TAudioFormatInfo;
  Input, Output: TBytes;
  Frames, Rate, I, J, Count, Bytes, EmptyReads, Capacity, Peak, Sample: integer;
  Gain: double;
  Stereo, Target: PSmallInt;
  procedure Write32(Index, Value: integer);
  begin
    Value := NtoLE(Value);
    Move(Value, Wave[Index], 4);
  end;
begin
  Result := false;
  Decoder := nil;
  Converter := nil;
  Dst := nil;
  try
    for I := 0 to AudioDecoders.Count - 1 do
    begin
      Decoder := IAudioDecoder(AudioDecoders[I]).Open(FileName);
      if Assigned(Decoder) then Break;
    end;
    if Decoder = nil then Exit;
    Src := Decoder.GetAudioFormatInfo;
    if (Src = nil) or not (Src.Channels in [1, 2]) then Exit;
    Rate := Round(Src.SampleRate);
    if (Rate < 8000) or (Rate > 96000) or (Src.FrameSize <= 0) then Exit;
    // Keep the backing rate. Only the mono take needs resampling.
    Dst := TAudioFormatInfo.Create(2, Rate, asfS16);
    Converter := TAudioConverter_SDL.Create;
    if not Converter.Init(Src, Dst) then Exit;
    SetLength(Input, 4096 * Src.FrameSize);
    SetLength(Output, Converter.GetOutputBufferSize(Length(Input)));
    Capacity := Ceil(Length(FVoice) * (Rate / VoiceRate));
    SetLength(Wave, HeaderSize + 4 * Capacity);
    Peak := 1;
    for I := 0 to High(FVoice) do Peak := Max(Peak, Abs(FVoice[I]));
    Gain := Min(8.0, 17000.0 / Peak);
    Frames := 0;
    EmptyReads := 0;
    while (Frames < Capacity) and not Terminated do
    begin
      Count := Decoder.ReadData(@Input[0], Length(Input));
      if Decoder.Error or (Count < 0) or (Count mod Src.FrameSize <> 0) then Exit;
      // The decoder can time out while waiting for the next packet.
      if Count = 0 then
      begin
        if Decoder.EOF then Break;
        Inc(EmptyReads);
        if EmptyReads >= 100 then Exit;
        Sleep(1);
        Continue;
      end;
      EmptyReads := 0;
      Bytes := Converter.Convert(@Input[0], @Output[0], Count);
      if Bytes <= 0 then Exit;
      Stereo := PSmallInt(@Output[0]);
      Target := PSmallInt(@Wave[HeaderSize + Frames * 4]);
      for I := 0 to Min(Bytes div 4, Capacity - Frames) - 1 do
      begin
        J := Int64(Frames) * VoiceRate div Rate;
        Sample := Round(FVoice[J] * Gain);
        Target[2*I] := NtoLE(SmallInt(EnsureRange(Stereo[2*I] div 2 + Sample, -32768, 32767)));
        Target[2*I+1] := NtoLE(SmallInt(EnsureRange(Stereo[2*I+1] div 2 + Sample, -32768, 32767)));
        Inc(Frames);
      end;
      if Decoder.EOF then Break;
    end;
    if Terminated or Decoder.Error or (Frames = 0) or (Frames + Rate div 4 < Capacity) then Exit;
    SetLength(Wave, HeaderSize + Frames * 4);
    Move(Header[1], Wave[0], HeaderSize);
    Write32(4, Length(Wave) - 8);
    Write32(24, Rate);
    Write32(28, Rate * 4);
    Write32(40, Frames * 4);
    Result := true;
  finally
    Converter.Free;
    Dst.Free;
    Decoder.Free;
  end;
end;

function TReplayMix.Save: UTF8String;
var Folder, FileName: IPath; Stream: TFileStream;
begin
  Result := '';
  if Length(Wave) <= HeaderSize then Exit;
  Folder := Platform.GetGameUserPath.Append('Replays');
  if not Folder.CreateDirectory(true) then Exit;
  // Reserve a new directory atomically. Never derive paths from song or singer names.
  Folder := Folder.Append(FormatDateTime('yyyy-mm-dd_hh-nn-ss-zzz', Now));
  if not Folder.CreateDirectory then Exit;
  FileName := Folder.Append('mix.wav');
  Stream := TBinaryFileStream.Create(FileName, fmCreate);
  try
    Stream.WriteBuffer(Wave[0], Length(Wave));
  finally
    Stream.Free;
  end;
  Result := FileName.ToUTF8;
end;

end.
