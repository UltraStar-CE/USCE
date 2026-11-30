unit UPartyCheer;

{$IFDEF FPC}{$MODE Delphi}{$ENDIF}

interface

uses UMusic, USong;

const
  PartyCheerMaxPoints = 5000;
  PartyCheerTargetShare = 0.8;

type
  TPartyCheerScore = record
  private type
    TSpan = record
      First, Last: Double;
    end;
    TChartSpan = record
      Media: TSpan;
      PreviousTime: Double;
    end;
  private
    FChart: array of TChartSpan;
    FPlayed: array of TSpan;
    FSupportTime: array of Double;
    FTotalTime, FPlayedTime, FPosition: Double;
    function ChartTimeAt(Position: Double): Double;
    function AddPlayedTime(First, Last: Double): Double;
  public
    procedure Reset;
    procedure Start(const Tracks: array of TLines; Song: TSong;
      const VoiceIndices: array of Integer; StartPosition, EndPosition: Double;
      TeamCount: Integer);
    procedure Seek(Position: Double);
    procedure Advance(Position: Double; Playing: Boolean;
      const ActiveCounts: array of Integer; EligibleCount: Integer);
    function Points(TeamIndex: Integer): Integer;
    function SingableProgress: Double;
  end;

implementation

uses Math, Generics.Collections, Generics.Defaults, UNote;

function CompareSpan({$IFDEF FPC}constref{$ELSE}const{$ENDIF}
  Left, Right: TPartyCheerScore.TSpan): Integer;
begin
  if Left.First < Right.First then Result := -1
  else if Left.First > Right.First then Result := 1
  else Result := 0;
end;

procedure TPartyCheerScore.Reset;
begin
  FChart := nil;
  FPlayed := nil;
  FSupportTime := nil;
  FTotalTime := 0;
  FPlayedTime := 0;
  FPosition := 0;
end;

procedure TPartyCheerScore.Start(const Tracks: array of TLines; Song: TSong;
  const VoiceIndices: array of Integer; StartPosition, EndPosition: Double;
  TeamCount: Integer);
var
  Notes: TList<TSpan>;
  Seen: array of Boolean;
  VoiceIndex, I, Count: Integer;
  Line: TLine;
  Note: TLineFragment;
  Span: TSpan;
begin
  Reset;
  if not IsNan(StartPosition) and not IsInfinite(StartPosition) then
    FPosition := StartPosition;
  if (TeamCount <= 0) or (Song = nil) or (Song.BPM < MIN_BPM) or
     IsNan(StartPosition) or IsNan(EndPosition) or (EndPosition <= StartPosition) then Exit;

  SetLength(FSupportTime, TeamCount);
  SetLength(Seen, Length(Tracks));
  Notes := TList<TSpan>.Create(TComparer<TSpan>.Construct(CompareSpan));
  try
    for VoiceIndex in VoiceIndices do
    begin
      if (VoiceIndex < 0) or (VoiceIndex > High(Tracks)) or Seen[VoiceIndex] then Continue;
      Seen[VoiceIndex] := true;
      for Line in Tracks[VoiceIndex].Lines do
        for Note in Line.Notes do
        begin
          if Note.ScoreExcluded or (Note.NoteType = ntFreestyle) or (Note.Duration <= 0) then Continue;
          Span.First := Max(StartPosition, GetTimeFromBeat(Note.StartBeat, Song));
          Span.Last := Min(EndPosition, GetTimeFromBeat(Note.EndBeat, Song));
          if Span.Last > Span.First then Notes.Add(Span);
        end;
    end;

    // Merge voices and overlapping notes. Each second is singable at most once.
    Notes.Sort;
    SetLength(FChart, Notes.Count);
    Count := 0;
    for Span in Notes do
    begin
      if (Count > 0) and (Span.First <= FChart[Count - 1].Media.Last) then
        FChart[Count - 1].Media.Last := Max(Span.Last, FChart[Count - 1].Media.Last)
      else
      begin
        FChart[Count].Media := Span;
        Inc(Count);
      end;
    end;
    SetLength(FChart, Count);
    for I := 0 to High(FChart) do
    begin
      FChart[I].PreviousTime := FTotalTime;
      FTotalTime := FTotalTime + (FChart[I].Media.Last - FChart[I].Media.First);
    end;
  finally
    Notes.Free;
  end;
end;

function TPartyCheerScore.ChartTimeAt(Position: Double): Double;
var
  Left, Right, Mid: Integer;
begin
  // Find the last interval that begins at or before this media position.
  Left := 0;
  Right := Length(FChart);
  while Left < Right do
  begin
    Mid := Left + (Right - Left) div 2;
    if FChart[Mid].Media.First <= Position then Left := Mid + 1
    else Right := Mid;
  end;
  Result := 0;
  if Left > 0 then
    with FChart[Left - 1] do
      Result := PreviousTime + (Min(Position, Media.Last) - Media.First);
end;

function TPartyCheerScore.AddPlayedTime(First, Last: Double): Double;
var
  I, J, OldCount, TailCount: Integer;
begin
  // Work in cumulative singable time so rests disappear from the played spans.
  // Keep their union across seeks, including playback with no active supporters.
  Result := Last - First;
  OldCount := Length(FPlayed);
  I := 0;
  while (I < OldCount) and (FPlayed[I].Last < First) do Inc(I);
  J := I;
  while (J < OldCount) and (FPlayed[J].First <= Last) do
  begin
    Result := Result - Max(0.0, Min(Last, FPlayed[J].Last) - Max(First, FPlayed[J].First));
    Inc(J);
  end;
  if J > I then
  begin
    First := Min(First, FPlayed[I].First);
    Last := Max(Last, FPlayed[J - 1].Last);
  end;
  TailCount := OldCount - J;
  if I = J then SetLength(FPlayed, OldCount + 1);
  if (TailCount > 0) and (J <> I + 1) then
    Move(FPlayed[J], FPlayed[I + 1], TailCount * SizeOf(TSpan));
  if J > I + 1 then SetLength(FPlayed, I + 1 + TailCount);
  FPlayed[I].First := First;
  FPlayed[I].Last := Last;
  Result := Max(0.0, Result);
end;

procedure TPartyCheerScore.Seek(Position: Double);
begin
  if not IsNan(Position) and not IsInfinite(Position) then FPosition := Position;
end;

procedure TPartyCheerScore.Advance(Position: Double; Playing: Boolean;
  const ActiveCounts: array of Integer; EligibleCount: Integer);
var
  First, Last, Elapsed: Double;
  TeamIndex: Integer;
begin
  if IsNan(Position) or IsInfinite(Position) then Exit;
  if Playing and (Position > FPosition) and (FTotalTime > 0) then
  begin
    First := ChartTimeAt(FPosition);
    Last := ChartTimeAt(Position);
    if Last > First then
    begin
      Elapsed := AddPlayedTime(First, Last);
      FPlayedTime := FPlayedTime + Elapsed;
      if EligibleCount > 0 then
        for TeamIndex := 0 to Min(High(FSupportTime), High(ActiveCounts)) do
          FSupportTime[TeamIndex] := FSupportTime[TeamIndex] +
            Elapsed * (EnsureRange(ActiveCounts[TeamIndex], 0, EligibleCount) / EligibleCount);
    end;
  end;
  FPosition := Position;
end;

function TPartyCheerScore.Points(TeamIndex: Integer): Integer;
var
  Share: Double;
begin
  Result := 0;
  if (TeamIndex < 0) or (TeamIndex > High(FSupportTime)) or (FTotalTime <= 0) then Exit;
  Share := Min(1.0, FSupportTime[TeamIndex] / (FTotalTime * PartyCheerTargetShare));
  Result := Floor(Share * PartyCheerMaxPoints + 1e-8);
end;

function TPartyCheerScore.SingableProgress: Double;
begin
  Result := 0;
  if FTotalTime > 0 then Result := Min(1.0, FPlayedTime / FTotalTime);
end;

end.
