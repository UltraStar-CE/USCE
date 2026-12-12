unit UMidiInputALSA;

{$mode Delphi}

interface

type
  TMidiNoteProc = procedure(Note: Byte) of object;

procedure OpenNativeMidiIn(const Callback: TMidiNoteProc);
procedure CloseNativeMidiIn;
procedure PollNativeMidiIn;

implementation

uses
  CTypes, Dynlibs, SysUtils, ULog;

const
  MidiThroughClient = 14; // SNDRV_SEQ_CLIENT_DUMMY, including all numbered and duplex ports
  SeqOpenInput = 2;
  SeqNonBlock = 1;
  PortRead = 1 shl 0;
  PortWrite = 1 shl 1;
  PortAllowReadSubscription = 1 shl 5;
  PortTypeMidi = 1 shl 1;
  PortTypeApplication = 1 shl 20;
  MaxEventsPerFrame = 64;

var
  LibraryHandle: TLibHandle;
  MidiSequencer, Decoder: Pointer;
  OnNote: TMidiNoteProc;
  SeqOpen: function(out Seq: Pointer; Name: PAnsiChar; Streams, Mode: cint): cint; cdecl;
  SeqClose: function(Seq: Pointer): cint; cdecl;
  CreatePort: function(Seq: Pointer; Name: PAnsiChar; Capability, PortType: cuint): cint; cdecl;
  OwnClient: function(Seq: Pointer): cint; cdecl;
  ClientInfoAlloc: function(out Info: Pointer): cint; cdecl;
  ClientInfoFree: procedure(Info: Pointer); cdecl;
  SetClient: procedure(Info: Pointer; Client: cint); cdecl;
  GetClient: function(Info: Pointer): cint; cdecl;
  NextClient: function(Seq, Info: Pointer): cint; cdecl;
  PortInfoAlloc: function(out Info: Pointer): cint; cdecl;
  PortInfoFree: procedure(Info: Pointer); cdecl;
  SetPortClient, SetPort: procedure(Info: Pointer; Value: cint); cdecl;
  GetPort: function(Info: Pointer): cint; cdecl;
  GetPortCaps, GetPortType: function(Info: Pointer): cuint; cdecl;
  GetPortName: function(Info: Pointer): PAnsiChar; cdecl;
  NextPort: function(Seq, Info: Pointer): cint; cdecl;
  ConnectFrom: function(Seq: Pointer; Port, SourceClient, SourcePort: cint): cint; cdecl;
  ReadEvent: function(Seq: Pointer; out Event: Pointer): cint; cdecl;
  NewDecoder: function(BufferSize: csize_t; out Parser: Pointer): cint; cdecl;
  FreeDecoder: procedure(Parser: Pointer); cdecl;
  DisableRunningStatus: procedure(Parser: Pointer; Enabled: cint); cdecl;
  DecodeEvent: function(Parser: Pointer; Bytes: PByte; Size: clong; Event: Pointer): clong; cdecl;

function Bind(var Method; const Name: AnsiString): Boolean;
begin
  Pointer(Method) := GetProcedureAddress(LibraryHandle, Name);
  Result := Pointer(Method) <> nil;
end;

function LoadALSA: Boolean;
begin
  if LibraryHandle <> NilHandle then Exit(True);
  LibraryHandle := LoadLibrary('libasound.so.2');
  if LibraryHandle = NilHandle then Exit(False);
  Result := Bind(SeqOpen, 'snd_seq_open') and Bind(SeqClose, 'snd_seq_close') and
    Bind(CreatePort, 'snd_seq_create_simple_port') and Bind(OwnClient, 'snd_seq_client_id') and
    Bind(ClientInfoAlloc, 'snd_seq_client_info_malloc') and Bind(ClientInfoFree, 'snd_seq_client_info_free') and
    Bind(SetClient, 'snd_seq_client_info_set_client') and Bind(GetClient, 'snd_seq_client_info_get_client') and
    Bind(NextClient, 'snd_seq_query_next_client') and Bind(PortInfoAlloc, 'snd_seq_port_info_malloc') and
    Bind(PortInfoFree, 'snd_seq_port_info_free') and Bind(SetPortClient, 'snd_seq_port_info_set_client') and
    Bind(SetPort, 'snd_seq_port_info_set_port') and Bind(GetPort, 'snd_seq_port_info_get_port') and
    Bind(GetPortCaps, 'snd_seq_port_info_get_capability') and Bind(GetPortType, 'snd_seq_port_info_get_type') and
    Bind(GetPortName, 'snd_seq_port_info_get_name') and Bind(NextPort, 'snd_seq_query_next_port') and
    Bind(ConnectFrom, 'snd_seq_connect_from') and Bind(ReadEvent, 'snd_seq_event_input') and
    Bind(NewDecoder, 'snd_midi_event_new') and Bind(FreeDecoder, 'snd_midi_event_free') and
    Bind(DisableRunningStatus, 'snd_midi_event_no_status') and Bind(DecodeEvent, 'snd_midi_event_decode');
  if not Result then
  begin
    UnloadLibrary(LibraryHandle);
    LibraryHandle := NilHandle;
  end;
end;

function ConnectFirstSource(DestinationPort: cint): Boolean;
const
  SourceCapabilities = PortRead or PortAllowReadSubscription;
var
  ClientInfo, PortInfo: Pointer;
  Client, LocalClient: cint;
  SourceName: AnsiString;
begin
  Result := False;
  if ClientInfoAlloc(ClientInfo) < 0 then Exit;
  try
    if PortInfoAlloc(PortInfo) < 0 then Exit;
    try
      LocalClient := OwnClient(MidiSequencer);
      SetClient(ClientInfo, -1);
      while NextClient(MidiSequencer, ClientInfo) >= 0 do
      begin
        Client := GetClient(ClientInfo);
        if (Client = LocalClient) or (Client = MidiThroughClient) then Continue;
        SetPortClient(PortInfo, Client);
        SetPort(PortInfo, -1);
        while NextPort(MidiSequencer, PortInfo) >= 0 do
        begin
          if (GetPortCaps(PortInfo) and SourceCapabilities) <> SourceCapabilities then Continue;
          if (GetPortType(PortInfo) and PortTypeMidi) = 0 then Continue;
          SourceName := AnsiString(GetPortName(PortInfo));
          if ConnectFrom(MidiSequencer, DestinationPort, Client, GetPort(PortInfo)) = 0 then
          begin
            Log.LogInfo('Opened MIDI-IN: ' + SourceName, 'UMidiInputALSA.OpenMidiIn');
            Exit(True);
          end;
        end;
      end;
    finally
      PortInfoFree(PortInfo);
    end;
  finally
    ClientInfoFree(ClientInfo);
  end;
end;

procedure OpenNativeMidiIn(const Callback: TMidiNoteProc);
var
  Status, Port: cint;
begin
  if (MidiSequencer <> nil) or not Assigned(Callback) then Exit;
  if not LoadALSA then
  begin
    Log.LogWarn('Could not load ALSA MIDI support from libasound.so.2', 'UMidiInputALSA.OpenMidiIn');
    Exit;
  end;
  Status := SeqOpen(MidiSequencer, 'default', SeqOpenInput, SeqNonBlock);
  if Status < 0 then
  begin
    Log.LogWarn(Format('Could not open ALSA MIDI sequencer (error %d)', [Status]), 'UMidiInputALSA.OpenMidiIn');
    Exit;
  end;
  try
    Port := CreatePort(MidiSequencer, 'USCE MIDI input', PortWrite, PortTypeMidi or PortTypeApplication);
    if (Port < 0) or (NewDecoder(0, Decoder) < 0) then
    begin
      Log.LogWarn('Could not initialize ALSA MIDI input port or decoder', 'UMidiInputALSA.OpenMidiIn');
      Exit;
    end;
    if not ConnectFirstSource(Port) then
    begin
      Log.LogInfo('No usable ALSA MIDI input source found', 'UMidiInputALSA.OpenMidiIn');
      Exit;
    end;
    DisableRunningStatus(Decoder, 1);
    OnNote := Callback;
  finally
    if not Assigned(OnNote) then CloseNativeMidiIn;
  end;
end;

procedure CloseNativeMidiIn;
begin
  OnNote := nil;
  if Decoder <> nil then
  begin
    FreeDecoder(Decoder);
    Decoder := nil;
  end;
  if MidiSequencer <> nil then
  begin
    SeqClose(MidiSequencer);
    MidiSequencer := nil;
  end;
end;

procedure PollNativeMidiIn;
var
  I: Integer;
  Event: Pointer;
  Data: array[0..2] of Byte;
begin
  for I := 1 to MaxEventsPerFrame do
  begin
    // ALSA owns the event memory until the next read. Decode only complete Note On messages.
    if not Assigned(OnNote) or (ReadEvent(MidiSequencer, Event) < 0) then Exit;
    if (DecodeEvent(Decoder, @Data[0], SizeOf(Data), Event) = SizeOf(Data)) and
       ((Data[0] and $F0) = $90) and (Data[1] < $80) and (Data[2] > 0) then
      OnNote(Data[1]);
  end;
end;

end.
