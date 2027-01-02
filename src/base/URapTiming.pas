unit URapTiming;

{$mode delphi}{$H+}

interface

uses Classes, SysUtils, UVocalWorker;

type
  TRapPCM = array of SmallInt;

  // Access to history is serialized by the existing capture buffer lock.
  TRapTiming = class(TThread)
  private
    FHistory, FPending: TRapPCM;
    FCursor, FCount, FRate, FPendingRate: integer;
    FEndUs: Int64;
    FWorker: TVocalWorker;
    FLock: TRTLCriticalSection;
    FWake: PRTLEvent;
    FText: UTF8String;
    FRevision, FScore: integer;
  protected
    procedure Execute; override;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Append(Samples: PSmallInt; Count, Rate: integer; EndUs: Int64; Reset: boolean);
    procedure Clear;
    procedure Submit(FirstUs, LastUs: Int64; const Metadata: UTF8String);
    function TakeScore: integer;
  end;

implementation

uses Math, ULog;

constructor TRapTiming.Create;
begin
  inherited Create(true);
  InitCriticalSection(FLock);
  FWake := RTLEventCreate;
  FScore := -1;
  SetLength(FHistory, 12 * 192000);
  Start;
end;

destructor TRapTiming.Destroy;
begin
  Terminate;
  RTLEventSetEvent(FWake);
  EnterCriticalSection(FLock);
  if Assigned(FWorker) then FWorker.Cancel;
  LeaveCriticalSection(FLock);
  WaitFor;
  FWorker.Free;
  RTLEventDestroy(FWake);
  DoneCriticalSection(FLock);
  inherited;
end;

procedure TRapTiming.Clear;
begin
  FCount := 0;
  EnterCriticalSection(FLock);
  Inc(FRevision);
  FPending := nil;
  FScore := -1;
  LeaveCriticalSection(FLock);
end;

procedure TRapTiming.Append(Samples: PSmallInt; Count, Rate: integer; EndUs: Int64; Reset: boolean);
var N, Capacity: integer;
begin
  if Reset or (Rate <> FRate) then
  begin
    FCount := 0;
    FCursor := 0;
  end;
  if (Rate < 8000) or (Rate > 192000) or (Count < 1) or (Count > 12 * Rate) then Exit;
  FRate := Rate;
  Capacity := 12 * Rate;
  N := Min(Count, Capacity - FCursor);
  Move(Samples^, FHistory[FCursor], 2*N);
  if Count > N then Move(Samples[N], FHistory[0], 2*(Count-N));
  FCursor := (FCursor + Count) mod Capacity;
  FCount := Min(Capacity, FCount + Count);
  FEndUs := EndUs;
end;

procedure TRapTiming.Submit(FirstUs, LastUs: Int64; const Metadata: UTF8String);
var A, N, Count, Capacity: integer; Back: Int64; Samples: TRapPCM;
begin
  if (FCount = 0) or (FirstUs >= LastUs) or (FEndUs < LastUs - 120000) or
     (FEndUs > LastUs + 1000000) or (Length(Metadata) > 65536) then Exit;
  Back := Round((FEndUs - FirstUs) * 0.000001 * FRate);
  if (Back < 1) or (Back > FCount) then Exit;
  Count := Min(Back, Round((LastUs + 150000 - FirstUs) * 0.000001 * FRate));
  Capacity := 12 * FRate;
  A := (FCursor + Capacity - Back) mod Capacity;
  N := Min(Count, Capacity - A);
  SetLength(Samples, Count);
  Move(FHistory[A], Samples[0], 2*N);
  if Count > N then Move(FHistory[0], Samples[N], 2*(Count-N));
  EnterCriticalSection(FLock);
  Inc(FRevision);
  FScore := -1;
  FPending := Samples;
  FPendingRate := FRate;
  FText := Metadata;
  LeaveCriticalSection(FLock);
  RTLEventSetEvent(FWake);
end;

function TRapTiming.TakeScore: integer;
begin
  EnterCriticalSection(FLock);
  Result := FScore;
  FScore := -1;
  LeaveCriticalSection(FLock);
end;

procedure TRapTiming.Execute;
var Samples: TRapPCM; Rate, I, Revision: integer; Metadata: UTF8String;
    PCM, Reply: TVocalSamples; Worker: TVocalWorker;
begin
  try
    Worker := TVocalWorker.Create;
    EnterCriticalSection(FLock);
    FWorker := Worker;
    LeaveCriticalSection(FLock);
    while not Terminated do
    begin
      RTLEventWaitFor(FWake);
      if Terminated then Exit;
      EnterCriticalSection(FLock);
      Revision := FRevision;
      Samples := FPending;
      FPending := nil;
      Metadata := FText;
      Rate := FPendingRate;
      LeaveCriticalSection(FLock);
      if Length(Samples) = 0 then Continue;
      SetLength(PCM, 2 * Length(Samples));
      for I := 0 to High(Samples) do
      begin
        PCM[2*I] := Samples[I] / 32768;
        PCM[2*I+1] := PCM[2*I];
      end;
      Samples := nil;
      Reply := Worker.Request(6, Rate, PCM, Metadata);
      PCM := nil;
      if Length(Reply) <> 1 then Continue;
      EnterCriticalSection(FLock);
      if Revision = FRevision then FScore := EnsureRange(Round(Reply[0]), 0, 100);
      LeaveCriticalSection(FLock);
    end;
  except
    on E: Exception do if not Terminated then Log.LogError(E.Message, 'Rap timing');
  end;
end;

end.
