unit UMidiInputQueue;

{$mode Delphi}

interface

type
  TMidiNoteProc = procedure(Note: Byte) of object;
  TMidiNoteBuffer = array[0..63] of Byte;

function BeginMidiInput(const Callback: TMidiNoteProc): PtrUInt;
procedure EndMidiInput;
procedure QueueMidiNotes(Session: PtrUInt; const Notes: array of Byte);
procedure PollMidiNotes;

implementation

uses Math;

var
  QueueLock: TRTLCriticalSection;
  OnNote: TMidiNoteProc;
  Generation, ActiveSession: PtrUInt;
  Pending: TMidiNoteBuffer;
  PendingCount: Integer;

function BeginMidiInput(const Callback: TMidiNoteProc): PtrUInt;
begin
  Inc(Generation);
  if Generation = 0 then Inc(Generation);
  OnNote := Callback;
  EnterCriticalSection(QueueLock);
  ActiveSession := Generation;
  LeaveCriticalSection(QueueLock);
  Result := Generation;
end;

procedure EndMidiInput;
begin
  OnNote := nil;
  EnterCriticalSection(QueueLock);
  ActiveSession := 0;
  PendingCount := 0;
  LeaveCriticalSection(QueueLock);
end;

procedure QueueMidiNotes(Session: PtrUInt; const Notes: array of Byte);
var
  Count: Integer;
begin
  // The driver callback only copies events. The editor runs in PollMidiNotes.
  EnterCriticalSection(QueueLock);
  if (ActiveSession <> 0) and (Session = ActiveSession) then
  begin
    Count := Min(Length(Notes), Length(Pending) - PendingCount);
    if Count > 0 then
    begin
      Move(Notes[0], Pending[PendingCount], Count);
      Inc(PendingCount, Count);
    end;
  end;
  LeaveCriticalSection(QueueLock);
end;

procedure PollMidiNotes;
var
  Notes: TMidiNoteBuffer;
  Session: PtrUInt;
  Index, Count: Integer;
begin
  if not Assigned(OnNote) or (TryEnterCriticalSection(QueueLock) = 0) then Exit;
  Count := PendingCount;
  Move(Pending[0], Notes[0], Count);
  PendingCount := 0;
  Session := ActiveSession;
  LeaveCriticalSection(QueueLock);
  for Index := 0 to Count - 1 do
  begin
    if not Assigned(OnNote) or (Session <> Generation) then Break;
    OnNote(Notes[Index]);
  end;
end;

initialization
  InitCriticalSection(QueueLock);
finalization
  DoneCriticalSection(QueueLock);
end.
