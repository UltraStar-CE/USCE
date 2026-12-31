unit UReplayPCM;

{$mode delphi}

interface

// Physical inputs share one song clock and one mono mix, independent of player count.
const
  VoiceRate = 44100;
  MaxReplaySeconds = 600;

type
  TVoiceMix = array of integer;

function ReplayFrameCount(VoiceSamples, Rate: integer): integer;
procedure BeginTake(Seconds: double);
procedure IncludeMic(Source: Pointer; DelayMs: integer);
procedure SetTakeClock(HostUs: Int64; SongSeconds: double; Running: boolean);
procedure RecordMic(Source: Pointer; Samples: PSmallInt; Count, Rate: integer; EndUs: Int64);
function EndTake: TVoiceMix;
procedure DiscardTake;

implementation

uses Math, SysUtils;

type
  TMic = record
    Source: Pointer;
    DelayUs, LastUs: Int64;
    NextFrame: integer;
  end;

var
  Guard: TRTLCriticalSection;
  Mix: TVoiceMix;
  Mics: array of TMic;
  Epoch, StartUs: Int64;
  Recording, Received: boolean;

procedure DiscardTake;
begin
  EnterCriticalSection(Guard);
  try
    Recording := false;
    Received := false;
    Mics := nil;
    Mix := nil;
  finally
    LeaveCriticalSection(Guard);
  end;
end;

function ReplayFrameCount(VoiceSamples, Rate: integer): integer;
begin
  // Floating-point ceil can add a frame whose source index is VoiceSamples.
  Result := (Int64(VoiceSamples) * Rate + VoiceRate - 1) div VoiceRate;
end;

procedure BeginTake(Seconds: double);
begin
  DiscardTake;
  if (Seconds > 0) and (Seconds <= MaxReplaySeconds) then
    SetLength(Mix, Ceil(Seconds * VoiceRate));
end;

procedure IncludeMic(Source: Pointer; DelayMs: integer);
begin
  if (Source = nil) or (Mix = nil) then Exit;
  SetLength(Mics, Length(Mics) + 1);
  Mics[High(Mics)].Source := Source;
  Mics[High(Mics)].DelayUs := Int64(DelayMs) * 1000;
end;

procedure SetTakeClock(HostUs: Int64; SongSeconds: double; Running: boolean);
var I: integer;
begin
  EnterCriticalSection(Guard);
  try
    Recording := Running and (Length(Mics) > 0);
    StartUs := HostUs;
    Epoch := StartUs - Round(SongSeconds * 1000000);
    for I := 0 to High(Mics) do Mics[I].LastUs := 0;
  finally
    LeaveCriticalSection(Guard);
  end;
end;

procedure RecordMic(Source: Pointer; Samples: PSmallInt; Count, Rate: integer; EndUs: Int64);
var I, J, StartFrame, First, Last, N, Offset: integer; BlockUs: Int64;
begin
  if (EndUs <= 0) or (Rate <= 0) or (Count < 1) then Exit;
  EnterCriticalSection(Guard);
  try
    if not Recording then Exit;
    for I := 0 to High(Mics) do
      if Mics[I].Source = Source then
      begin
        BlockUs := Round(Count * 1000000.0 / Rate);
        // Keep adjacent blocks contiguous. Leave silence for a dropped callback.
        Last := Round((EndUs - Epoch - Mics[I].DelayUs) * (VoiceRate / 1000000.0));
        First := Last - Round(Count * (VoiceRate / Rate));
        if (Mics[I].LastUs <> 0) and
           (Abs(EndUs - BlockUs - Mics[I].LastUs) < 5000) then
          First := Mics[I].NextFrame;
        Mics[I].LastUs := EndUs;
        Mics[I].NextFrame := Last;
        N := Last - First;
        if N <= 0 then Exit;
        // A callback can straddle Play or Resume. Never include the earlier samples.
        StartFrame := Max(0, First + Ceil((StartUs - (EndUs - BlockUs)) * (VoiceRate / 1000000.0)));
        StartFrame := Max(StartFrame, First);
        if StartFrame >= Min(Last, Length(Mix)) then Exit;
        Received := true;
        for J := StartFrame to Min(Last, Length(Mix)) - 1 do
        begin
          Offset := Int64(J - First) * Count div N;
          Inc(Mix[J], Samples[Offset]);
        end;
        Exit;
      end;
  finally
    LeaveCriticalSection(Guard);
  end;
end;

function EndTake: TVoiceMix;
begin
  EnterCriticalSection(Guard);
  try
    Result := nil;
    Recording := false;
    if Received then Result := Mix;
    Mix := nil;
    Mics := nil;
    Received := false;
  finally
    LeaveCriticalSection(Guard);
  end;
end;

initialization
  InitCriticalSection(Guard);
finalization
  DoneCriticalSection(Guard);
end.
