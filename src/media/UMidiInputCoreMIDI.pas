unit UMidiInputCoreMIDI;

{$mode Delphi}
{$IFDEF DARWIN}
{$linkframework CoreFoundation}
{$linkframework CoreMIDI}
{$ENDIF}

interface

uses UMidiInputQueue;

procedure OpenNativeMidiIn(const CB: TMidiNoteProc);
procedure CloseNativeMidiIn;
procedure PollNativeMidiIn;

implementation

uses
  MacTypes, CFBase, CFString, MIDIServices, SysUtils, ULog;

type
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

procedure ReceiveNotes(PacketList: MIDIPacketListPtr; Session, Source: UnivPtr); mwpascal;
var
  Packet: PMidiPacketHeader;
  Data: PByte;
  RemainingPackets: Cardinal;
  RemainingBytes, Note, Count: Integer;
  Value: Byte;
  PendingNoteOn: Boolean;
  Notes: TMidiNoteBuffer;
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

  if Count > 0 then QueueMidiNotes(PtrUInt(Session), Slice(Notes, Count));
end;

procedure OpenNativeMidiIn(const CB: TMidiNoteProc);
var
  Name, DeviceName: CFStringRef;
  NewClient: MIDIClientRef;
  Candidate: MIDIEndpointRef;
  Index, Offline: LongInt;
  Buffer: array[0..255] of AnsiChar;
  Session: PtrUInt;
  Status: OSStatus;
begin
  if (InputPort <> 0) or not Assigned(CB) then Exit;
  if MIDIGetNumberOfSources = 0 then
  begin
    Log.LogInfo('No CoreMIDI input sources found', 'UMidiInputCoreMIDI.OpenMidiIn');
    Exit;
  end;
  Name := CFStringCreateWithCString(nil, 'UltraStar Community Edition', kCFStringEncodingUTF8);
  if Name = nil then
  begin
    Log.LogWarn('Could not allocate the CoreMIDI client and port name', 'UMidiInputCoreMIDI.OpenMidiIn');
    Exit;
  end;
  try
    // CoreMIDI releases this client when the process exits. Disposing the last
    // client explicitly can prevent creating another in this process.
    if Client = 0 then
    begin
      Status := MIDIClientCreate(Name, nil, nil, NewClient);
      if Status <> 0 then
      begin
        Log.LogWarn(Format('Could not create MIDI client (CoreMIDI error %d)', [Status]), 'UMidiInputCoreMIDI.OpenMidiIn');
        Exit;
      end;
      Client := NewClient;
    end;
    Session := BeginMidiInput(CB);
    Status := MIDIInputPortCreate(Client, Name, @ReceiveNotes, Pointer(Session), InputPort);
    if Status <> 0 then
    begin
      Log.LogWarn(Format('Could not create MIDI input port (CoreMIDI error %d)', [Status]), 'UMidiInputCoreMIDI.OpenMidiIn');
      Exit;
    end;
    for Index := 0 to LongInt(MIDIGetNumberOfSources) - 1 do
    begin
      Candidate := MIDIGetSource(Index);
      if Candidate = 0 then Continue;
      if (MIDIObjectGetIntegerProperty(Candidate, kMIDIPropertyOffline, Offline) = 0) and
        (Offline <> 0) then Continue;
      if MIDIPortConnectSource(InputPort, Candidate, nil) <> 0 then Continue;
      InputSource := Candidate;
      if MIDIObjectGetStringProperty(InputSource, kMIDIPropertyDisplayName, DeviceName) = 0 then
      begin
        if CFStringGetCString(DeviceName, @Buffer[0], SizeOf(Buffer), kCFStringEncodingUTF8) then
          Log.LogInfo('Opened MIDI-IN: ' + string(PAnsiChar(@Buffer[0])), 'UMidiInputCoreMIDI.OpenMidiIn');
        CFRelease(DeviceName);
      end;
      Exit;
    end;
    Log.LogInfo('No usable CoreMIDI input source found', 'UMidiInputCoreMIDI.OpenMidiIn');
  finally
    CFRelease(Name);
    if InputSource = 0 then CloseNativeMidiIn;
  end;
end;

procedure CloseNativeMidiIn;
begin
  EndMidiInput;
  if InputSource <> 0 then MIDIPortDisconnectSource(InputPort, InputSource);
  if InputPort <> 0 then MIDIPortDispose(InputPort);
  InputSource := 0;
  InputPort := 0;
end;

procedure PollNativeMidiIn;
begin
  PollMidiNotes;
end;

end.
