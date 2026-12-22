{* UltraStar Deluxe - Karaoke Game
 *
 * UltraStar Deluxe is the legal property of its developers, whose names
 * are too numerous to list here. Please refer to the COPYRIGHT
 * file distributed with this source distribution.
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; see the file COPYING. If not, write to
 * the Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
 * Boston, MA 02110-1301, USA.
 *
 * $URL$
 * $Id$
 *}

unit UMidiInput;

{$IFDEF FPC}{$mode Delphi}{$ENDIF}
{$I switches.inc}

interface

type
  TMidiNoteProc = procedure(Note: Byte) of object;

procedure OpenMidiIn(Callback: TMidiNoteProc);
procedure CloseMidiIn;
procedure PollMidiIn;

implementation

{$IF DEFINED(MSWINDOWS)}
uses Windows, MMSystem, SysUtils, ULog, UMidiInputQueue;

var
  InputHandle: HMIDIIN;

procedure ReceiveNote(Handle: HMIDIIN; Message: UINT; Session, Data, Timestamp: DWORD_PTR); stdcall;
var
  Note, Velocity: Byte;
begin
  if (Message <> MM_MIM_DATA) or ((Data and $F0) <> $90) then Exit;
  Note := (Data shr 8) and $FF;
  Velocity := (Data shr 16) and $FF;
  if (Note < $80) and (Velocity > 0) and (Velocity < $80) then QueueMidiNotes(Session, [Note]);
end;

procedure OpenMidiIn(Callback: TMidiNoteProc);
var
  Device: Integer;
  Caps: TMidiInCapsW;
  Error: MMRESULT;
  Session: PtrUInt;
begin
  if (InputHandle <> 0) or not Assigned(Callback) then Exit;
  for Device := 0 to Integer(midiInGetNumDevs) - 1 do
  begin
    Session := BeginMidiInput(Callback);
    Error := midiInOpen(@InputHandle, Device, DWORD_PTR(@ReceiveNote), Session, CALLBACK_FUNCTION);
    if Error = MMSYSERR_NOERROR then
    begin
      Error := midiInStart(InputHandle);
      if Error = MMSYSERR_NOERROR then
      begin
        if midiInGetDevCapsW(Device, @Caps, SizeOf(Caps)) = MMSYSERR_NOERROR then
          Log.LogInfo('Opened MIDI-IN: ' + UTF8Encode(UnicodeString(PWideChar(@Caps.szPname[0]))),
            'UMidiInput.OpenMidiIn');
        Exit;
      end;
      midiInClose(InputHandle);
    end;
    InputHandle := 0;
    EndMidiInput;
    Log.LogWarn(Format('Could not start MIDI-IN ID %d (WinMM error %d)', [Device, Error]), 'UMidiInput.OpenMidiIn');
  end;
  Log.LogInfo('No usable WinMM MIDI input device found', 'UMidiInput.OpenMidiIn');
end;

procedure CloseMidiIn;
begin
  EndMidiInput;
  if InputHandle = 0 then Exit;
  midiInStop(InputHandle);
  midiInReset(InputHandle);
  midiInClose(InputHandle);
  InputHandle := 0;
end;

procedure PollMidiIn;
begin
  PollMidiNotes;
end;

{$ELSEIF DEFINED(LINUX) OR DEFINED(DARWIN)}
uses
{$IFDEF LINUX}
  UMidiInputALSA;
{$ELSE}
  UMidiInputCoreMIDI;
{$ENDIF}

procedure OpenMidiIn(Callback: TMidiNoteProc);
begin
  OpenNativeMidiIn(Callback);
end;

procedure CloseMidiIn;
begin
  CloseNativeMidiIn;
end;

procedure PollMidiIn;
begin
  PollNativeMidiIn;
end;

{$ELSE}

procedure OpenMidiIn(Callback: TMidiNoteProc);
begin
end;

procedure CloseMidiIn;
begin
end;

procedure PollMidiIn;
begin
end;

{$ENDIF}

finalization
  CloseMidiIn;
end.
