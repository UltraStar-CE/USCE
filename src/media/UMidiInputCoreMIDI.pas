unit UMidiInputCoreMIDI;

{$mode Delphi}
{$IFDEF DARWIN}
{$linkframework CoreFoundation}
{$linkframework CoreMIDI}
{$ENDIF}

interface

type
  TMidiNoteProc = procedure(Note: Byte) of object;

procedure OpenMidiIn(const CB: TMidiNoteProc);
procedure CloseMidiIn;
procedure PollMidiIn;

implementation

uses
  MacTypes, CFBase, CFString, MIDIServices, ULog;

type
  TNoteBuffer = array[0..63] of Byte;
  // CoreMIDI's C header packs these fields to four bytes. FPC's older
  // MIDIServices translation does not express the packet layout on all CPUs.
  PMidiPacketHeader = ^TMidiPacketHeader;
  TMidiPacketHeader = packed record
    TimeStamp: QWord;
    Length: Word;
  end;

var
  Client: MIDIClientRef;
  InputPort: MIDIPortRef;
  InputSource: MIDIEndpointRef;
  OnNote: TMidiNoteProc;
  QueueLock: TRTLCriticalSection;
  QueuedNotes: TNoteBuffer;
  QueuedCount: Integer;
  Generation, ActiveGeneration: PtrUInt;

procedure ReceiveNotes(PacketList: MIDIPacketListPtr; Session, Source: UnivPtr); mwpascal;
var
  Packet: PMidiPacketHeader;
  Data: PByte;
  RemainingPackets: Cardinal;
  RemainingBytes, Note, Count: Integer;
  Value: Byte;
  PendingNoteOn: Boolean;
  Notes: TNoteBuffer;
  NextPacket: PtrUInt;
begin
  if PacketList = nil then Exit;
  RemainingPackets := PCardinal(PacketList)^;
  Packet := PMidiPacketHeader(PByte(PacketList) + SizeOf(Cardinal));
  Count := 0;
  while (RemainingPackets > 0) and (Count < Length(Notes)) do
  begin
    Data := PByte(Packet) + SizeOf(TMidiPacketHeader);
    RemainingBytes := Packet^.Length;
    NextPacket := PtrUInt(Data) + RemainingBytes;
    PendingNoteOn := False;
    Note := -1;

    // A SysEx start or continuation occupies the entire CoreMIDI packet.
    if (RemainingBytes > 0) and (Data^ >= $80) and (Data^ <> $F0) then
      while (RemainingBytes > 0) and (Count < Length(Notes)) do
      begin
        Value := Data^;
        Inc(Data);
        Dec(RemainingBytes);
        if Value >= $F8 then Continue; // Realtime bytes can interrupt a message.
        if Value >= $80 then
        begin
          PendingNoteOn := (Value and $F0) = $90;
          Note := -1;
        end
        else if PendingNoteOn then
        begin
          if Note < 0 then Note := Value
          else
          begin
            if Value <> 0 then
            begin
              Notes[Count] := Byte(Note);
              Inc(Count);
            end;
            PendingNoteOn := False;
          end;
        end;
      end;

    // Intel packets are contiguous. ARM rounds the next address to four bytes.
    {$IF DEFINED(CPUAARCH64) OR DEFINED(CPUARM)}
    NextPacket := (NextPacket + 3) and not PtrUInt(3);
    {$ENDIF}
    Packet := PMidiPacketHeader(NextPacket);
    Dec(RemainingPackets);
  end;

  if Count = 0 then Exit;
  // Keep the high-priority callback's lock limited to a small memory copy.
  EnterCriticalSection(QueueLock);
  try
    if ActiveGeneration <> PtrUInt(Session) then Exit;
    if Count > Length(QueuedNotes) - QueuedCount then
      Count := Length(QueuedNotes) - QueuedCount;
    if Count = 0 then Exit;
    Move(Notes[0], QueuedNotes[QueuedCount], Count);
    Inc(QueuedCount, Count);
  finally
    LeaveCriticalSection(QueueLock);
  end;
end;

procedure OpenMidiIn(const CB: TMidiNoteProc);
var
  Name, DeviceName: CFStringRef;
  Candidate: MIDIEndpointRef;
  Index, Offline: LongInt;
  Buffer: array[0..255] of AnsiChar;
begin
  if (InputPort <> 0) or not Assigned(CB) then Exit;
  if MIDIGetNumberOfSources = 0 then Exit;
  Name := CFStringCreateWithCString(nil, 'UltraStar Community Edition', kCFStringEncodingUTF8);
  if Name = nil then Exit;
  try
    if MIDIClientCreate(Name, nil, nil, Client) <> 0 then Exit;
    // Ignore any delayed callbacks from a previous editor session.
    Inc(Generation);
    if MIDIInputPortCreate(Client, Name, @ReceiveNotes, Pointer(Generation), InputPort) <> 0 then
      Exit;
    EnterCriticalSection(QueueLock);
    try
      ActiveGeneration := Generation;
    finally
      LeaveCriticalSection(QueueLock);
    end;
    for Index := 0 to LongInt(MIDIGetNumberOfSources) - 1 do
    begin
      Candidate := MIDIGetSource(Index);
      if Candidate = 0 then Continue;
      if (MIDIObjectGetIntegerProperty(Candidate, kMIDIPropertyOffline, Offline) = 0) and
        (Offline <> 0) then Continue;
      if MIDIPortConnectSource(InputPort, Candidate, nil) <> 0 then Continue;
      InputSource := Candidate;
      OnNote := CB;
      if MIDIObjectGetStringProperty(InputSource, kMIDIPropertyDisplayName, DeviceName) = 0 then
      begin
        if CFStringGetCString(DeviceName, @Buffer[0], SizeOf(Buffer), kCFStringEncodingUTF8) then
          Log.LogInfo('Opened MIDI-IN: ' + string(PAnsiChar(@Buffer[0])), 'UMidiInputCoreMIDI.OpenMidiIn');
        CFRelease(DeviceName);
      end;
      Exit;
    end;
  finally
    CFRelease(Name);
    if InputSource = 0 then CloseMidiIn;
  end;
end;

procedure CloseMidiIn;
begin
  OnNote := nil;
  EnterCriticalSection(QueueLock);
  try
    ActiveGeneration := 0;
    QueuedCount := 0;
  finally
    LeaveCriticalSection(QueueLock);
  end;
  if InputSource <> 0 then MIDIPortDisconnectSource(InputPort, InputSource);
  if InputPort <> 0 then MIDIPortDispose(InputPort);
  if Client <> 0 then MIDIClientDispose(Client);
  InputSource := 0;
  InputPort := 0;
  Client := 0;
end;

procedure PollMidiIn;
var
  Notes: TNoteBuffer;
  Count, Index: Integer;
  Session: PtrUInt;
begin
  if not Assigned(OnNote) or (TryEnterCriticalSection(QueueLock) = 0) then Exit;
  try
    Count := QueuedCount;
    Move(QueuedNotes[0], Notes[0], Count);
    QueuedCount := 0;
    Session := ActiveGeneration;
  finally
    LeaveCriticalSection(QueueLock);
  end;
  for Index := 0 to Count - 1 do
  begin
    if not Assigned(OnNote) or (Session <> Generation) then Break;
    OnNote(Notes[Index]);
  end;
end;

initialization
  InitCriticalSection(QueueLock);
finalization
  CloseMidiIn;
  DoneCriticalSection(QueueLock);
end.
