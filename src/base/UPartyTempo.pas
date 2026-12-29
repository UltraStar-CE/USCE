unit UPartyTempo;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

uses UPartyCheer;

const
  PartyTempoWarning = 5;
  PartyTempoDuration = 15;

type
  TPartyTempo = record
    Start: double;
    Rate: double;
    KeyEnd: double; // one whole phrase, in song seconds
    function Duration: double;
    function Active: boolean;
    function ToSong(Time: double): double;
    function ToPlayback(Time: double): double;
    function RateAt(SongTime: double): double;
    function ShiftSongTime(SongTime, RealSeconds: double): double;
    function CaptureCenterUs(SongCenter, NoteFirst, NoteLast: double;
      HalfWindowUs: int64): int64;
    function Status(SongTime: double; out Seconds: integer): integer;
  end;

function SungTempoWindow(const Chart: TPartyCheerScore; First, Last: double): boolean;
function SelectPartyTempoWindow(const Notes: TPartyCheerSpans; var First, Last: real): boolean;
function PlanPartyTempo(First, Last, StartChoice: double; Faster: boolean): TPartyTempo;

implementation

uses Math;

const
  FastRate = 1.15;
  SlowRate = 0.85;
  TempoTail = PartyTempoDuration * FastRate + 1;

function SungTempoWindow(const Chart: TPartyCheerScore; First, Last: double): boolean;
var
  Middle, Required: double;
begin
  // Require singing for at least a third of each half. Overlapping voices
  // count only once, and isolated notes either side of a break don't qualify.
  Required := (Last - First) / 6;
  Middle := Chart.ChartTimeAt((First + Last) / 2);
  Result := (Required > 0) and (Middle - Chart.ChartTimeAt(First) >= Required) and
    (Chart.ChartTimeAt(Last) - Middle >= Required);
end;

function SelectPartyTempoWindow(const Notes: TPartyCheerSpans; var First, Last: real): boolean;
var
  Chart: TPartyCheerScore;
  Note: TPartyCheerSpan;
  Earliest, Latest, Onset, Selected: double;
  Count: integer;
begin
  Result := false;
  Earliest := First + PartyTempoWarning;
  Latest := Last - TempoTail;
  if Latest < Earliest then Exit;
  Chart.Start(Notes, First, Last, 1);
  Count := 0;
  Selected := 0;
  for Note in Notes do
  begin
    Onset := Max(Earliest, Note.First);
    if (Onset > Latest) or (Note.Last <= Onset) then Continue;
    // The decoder chooses the direction later. Both windows must qualify.
    if not SungTempoWindow(Chart, Onset, Onset + PartyTempoDuration * SlowRate) then Continue;
    if not SungTempoWindow(Chart, Onset, Onset + PartyTempoDuration * FastRate) then Continue;
    Inc(Count);
    if Random(Count) = 0 then Selected := Onset;
  end;
  if Count = 0 then Exit;
  // Constrain the decoder's existing random start to the selected onset.
  First := Selected - PartyTempoWarning;
  Last := Selected + TempoTail;
  Result := true;
end;

function PlanPartyTempo(First, Last, StartChoice: double; Faster: boolean): TPartyTempo;
var
  Earliest, Latest: double;
begin
  Result := Default(TPartyTempo);
  Earliest := First + PartyTempoWarning;
  // Leave room for either direction and for the return to normal to be audible.
  Latest := Last - TempoTail;
  if Latest + 1e-6 < Earliest then Exit;
  Result.Start := Earliest + EnsureRange(StartChoice, 0.0, 1.0) * (Latest - Earliest);
  if Faster then Result.Rate := FastRate else Result.Rate := SlowRate;
end;

function TPartyTempo.Duration: double;
begin
  if KeyEnd > Start then Result := KeyEnd - Start else Result := PartyTempoDuration;
end;

function TPartyTempo.Active: boolean;
begin
  Result := (Rate > 0) and ((Rate <> 1) or (KeyEnd > Start));
end;

function TPartyTempo.ToSong(Time: double): double;
begin
  Result := Time;
  if Active and (Time > Start) then
    Result := Time + Min(PartyTempoDuration, Time - Start) * (Rate - 1);
end;

function TPartyTempo.ToPlayback(Time: double): double;
var
  Elapsed: double;
begin
  Result := Time;
  if not Active or (Time <= Start) then Exit;
  Elapsed := Min(PartyTempoDuration, (Time - Start) / Rate);
  Result := Time - Elapsed * (Rate - 1);
end;

function TPartyTempo.RateAt(SongTime: double): double;
begin
  if Active and (SongTime >= Start) and (SongTime < ToSong(Start + PartyTempoDuration)) then
    Result := Rate
  else
    Result := 1;
end;

function TPartyTempo.ShiftSongTime(SongTime, RealSeconds: double): double;
begin
  if Active then
    Result := ToSong(ToPlayback(SongTime) + RealSeconds)
  else
    Result := SongTime + RealSeconds;
end;

function TPartyTempo.CaptureCenterUs(SongCenter, NoteFirst, NoteLast: double;
  HalfWindowUs: int64): int64;
var
  FirstUs, LastUs: int64;
begin
  Result := Round(ToPlayback(SongCenter) * 1000000);
  FirstUs := Round(ToPlayback(NoteFirst) * 1000000);
  LastUs := Round(ToPlayback(NoteLast) * 1000000);
  if LastUs - FirstUs >= 2 * HalfWindowUs then
    Result := EnsureRange(Result, FirstUs + HalfWindowUs, LastUs - HalfWindowUs);
end;

function TPartyTempo.Status(SongTime: double; out Seconds: integer): integer;
var
  Time: double;
begin
  Result := 0;
  Seconds := 0;
  if not Active then Exit;
  Time := ToPlayback(SongTime) - Start;
  if (Time < -PartyTempoWarning) or (Time >= Duration) then Exit;
  if Time < 0 then
  begin
    Seconds := Ceil(-Time);
    Result := 1;
  end
  else
  begin
    Seconds := Ceil(Duration - Time);
    Result := 2;
  end;
end;

end.
