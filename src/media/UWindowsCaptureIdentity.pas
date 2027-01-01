// UltraStar Community Edition - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

unit UWindowsCaptureIdentity;
{$MODE Delphi}{$H+}

interface

type
  TWindowsCaptureMatch = (wcmNone, wcmModel, wcmUSB, wcmEndpoint);

function MatchWindowsCapture(const Endpoint, USB, Model, CandidateEndpoint,
  CandidateUSB, CandidateModel: UTF8String): TWindowsCaptureMatch;
function OtherWindowsCaptureHasPriority(Match, OtherMatch: TWindowsCaptureMatch;
  const Name, OtherName, CandidateName: UTF8String): boolean;

{$IFDEF MSWINDOWS}
function WindowsHandsFreeCapture(const Name: UTF8String): boolean;
function WindowsCaptureUSB(const Endpoint: UTF8String; out Serial, Model: UTF8String): UTF8String;
{$ENDIF}

implementation

{$IFDEF MSWINDOWS}
uses Windows, SysUtils;
{$ENDIF}

function MatchWindowsCapture(const Endpoint, USB, Model, CandidateEndpoint,
  CandidateUSB, CandidateModel: UTF8String): TWindowsCaptureMatch;
begin
  if (Endpoint = '') or (CandidateEndpoint = '') then Exit(wcmNone);
  if (Endpoint = CandidateEndpoint) and
     ((USB = '') or (CandidateUSB = '') or (USB = CandidateUSB)) then Exit(wcmEndpoint);
  if (USB <> '') and (USB = CandidateUSB) then Exit(wcmUSB);
  if (Model <> '') and (Model = CandidateModel) then Exit(wcmModel);
  Result := wcmNone;
end;

function OtherWindowsCaptureHasPriority(Match, OtherMatch: TWindowsCaptureMatch;
  const Name, OtherName, CandidateName: UTF8String): boolean;
begin
  if OtherMatch <> Match then Exit(OtherMatch > Match);
  if not (Match in [wcmModel, wcmUSB]) or (CandidateName = Name) then Exit(false);
  // Sibling endpoints on the same USB device share its serial. Reserve the
  // sibling's original name. If neither name survived, wait for a fresh scan.
  Result := (CandidateName = OtherName) or (Match = wcmUSB);
end;

{$IFDEF MSWINDOWS}
function CM_Get_Device_ID_List_SizeW(out Count: DWORD; Filter: PWideChar; Flags: DWORD): DWORD;
  stdcall; external 'cfgmgr32.dll';
function CM_Get_Device_ID_ListW(Filter, Buffer: PWideChar; Count, Flags: DWORD): DWORD;
  stdcall; external 'cfgmgr32.dll';
function CM_Locate_DevNodeW(out Node: DWORD; InstanceID: PWideChar; Flags: DWORD): DWORD;
  stdcall; external 'cfgmgr32.dll';
function CM_Get_Parent(out Parent: DWORD; Node, Flags: DWORD): DWORD;
  stdcall; external 'cfgmgr32.dll';
function CM_Get_Device_IDW(Node: DWORD; Buffer: PWideChar; Length, Flags: DWORD): DWORD;
  stdcall; external 'cfgmgr32.dll';
function CM_Get_DevNode_Registry_PropertyW(Node, Prop: DWORD; Kind, Buffer,
  Size: PDWORD; Flags: DWORD): DWORD; stdcall; external 'cfgmgr32.dll';

// Opening even a paused hands-free mic can switch the playback profile for
// several seconds. Check its parent without activating an audio stream.
// This only decides whether to defer a probe, never which device to record.
function WindowsHandsFreeCapture(const Name: UTF8String): boolean;
const
  AudioEndpoint: PWideChar = '{c166523c-fe0c-4a94-a586-f1a80cfbbf3e}';
  PresentClass = $100 or $200; // CM_GETIDLIST_FILTER_PRESENT | ..._CLASS
  CM_DRP_FRIENDLYNAME = $0D;
  CapturePrefix = 'SWD\MMDEVAPI\{0.0.1.';
var
  IDs: array of WideChar;
  ID: PWideChar;
  Node, Parent, Count, Kind, Size: DWORD;
  Buffer: array[0..511] of WideChar;
begin
  Result := false;
  if (Name = '') or (CM_Get_Device_ID_List_SizeW(Count, AudioEndpoint, PresentClass) <> 0) or
     (Count < 2) then Exit;
  SetLength(IDs, Count);
  if CM_Get_Device_ID_ListW(AudioEndpoint, @IDs[0], Count, PresentClass) <> 0 then Exit;
  ID := @IDs[0];
  while ID^ <> #0 do
  begin
    Size := SizeOf(Buffer);
    if (StrLComp(ID, PWideChar(UnicodeString(CapturePrefix)), Length(CapturePrefix)) = 0) and
       (CM_Locate_DevNodeW(Node, ID, 0) = 0) and
       (CM_Get_DevNode_Registry_PropertyW(Node, CM_DRP_FRIENDLYNAME, @Kind, @Buffer[0], @Size, 0) = 0) and
       (Kind = REG_SZ) and (UTF8Encode(UnicodeString(PWideChar(@Buffer[0]))) = Name) and
       (CM_Get_Parent(Parent, Node, 0) = 0) and
       (CM_Get_Device_IDW(Parent, @Buffer[0], Length(Buffer), 0) = 0) then
      Exit(Copy(UnicodeString(PWideChar(@Buffer[0])), 1, 10) = 'BTHHFENUM\');
    Inc(ID, StrLen(ID) + 1);
  end;
end;

function WindowsCaptureUSB(const Endpoint: UTF8String; out Serial, Model: UTF8String): UTF8String;
const
  CR_SUCCESS = 0;
  CM_DRP_CAPABILITIES = $10;
  CM_DEVCAP_UNIQUEID = $10;
var
  Node, Parent, Caps, Kind, Size: DWORD;
  Buffer: array[0..199] of WideChar;
  ID, ModelID: UnicodeString;
  Slash, Depth: integer;
begin
  Result := '';
  Serial := '';
  Model := '';
  if Endpoint = '' then Exit;

  ID := 'SWD\MMDEVAPI\' + UTF8Decode(Endpoint);
  if CM_Locate_DevNodeW(Node, PWideChar(ID), 0) <> CR_SUCCESS then Exit;
  for Depth := 1 to 16 do
  begin
    if CM_Get_Parent(Parent, Node, 0) <> CR_SUCCESS then Exit;
    Node := Parent;
    if CM_Get_Device_IDW(Node, @Buffer[0], Length(Buffer), 0) <> CR_SUCCESS then Exit;
    ID := UpperCase(UnicodeString(PWideChar(@Buffer[0])));
    if Copy(ID, 1, 8) <> 'USB\VID_' then Continue;
    Slash := Length(ID);
    while (Slash > 0) and (ID[Slash] <> '\') do Dec(Slash);
    if (Slash <= 5) or (Slash >= Length(ID)) then Exit;
    ModelID := Copy(ID, 5, Slash - 5);
    if Pos('&MI_', ModelID) <> 0 then Continue; // USB interface, not the physical device
    // Stop at this device even without a serial. Its parent can be a shared hub.
    Model := UTF8Encode(ModelID);
    Size := SizeOf(Caps);
    if (CM_Get_DevNode_Registry_PropertyW(Node, CM_DRP_CAPABILITIES, @Kind,
        @Caps, @Size, 0) <> CR_SUCCESS) or (Kind <> REG_DWORD) or
       (Size <> SizeOf(Caps)) or ((Caps and CM_DEVCAP_UNIQUEID) = 0) then Exit;
    Serial := UTF8Encode(Copy(ID, Slash + 1, MaxInt));
    Exit(UTF8Encode(ID));
  end;
end;
{$ENDIF}

end.
