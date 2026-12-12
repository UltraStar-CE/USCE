unit UPhoneAudioSnapshot;

{$IFDEF FPC}{$MODE Delphi}{$H+}{$ENDIF}

interface

uses fpjson, URemoteMicSlots;

type
  TPhoneSnapshotOwners = array[0..MaxPhoneMicSlots - 1] of UTF8String;

function ReadPhoneSnapshot(Message: TJSONObject; out Owners: TPhoneSnapshotOwners): boolean;
function PhoneLaneSnapshot(const Owner: UTF8String): UTF8String;

implementation

function ReadPhoneSnapshot(Message: TJSONObject; out Owners: TPhoneSnapshotOwners): boolean;
var
  Players: TJSONData;
  Entry: TJSONObject;
  I, Slot: integer;
begin
  for I := Low(Owners) to High(Owners) do Owners[I] := '';
  Players := Message.Find('players');
  Result := Players is TJSONArray;
  if not Result then Exit;
  for I := 0 to Players.Count - 1 do
    if Players.Items[I] is TJSONObject then
    begin
      Entry := TJSONObject(Players.Items[I]);
      Slot := Entry.Get('slot', 0);
      if (Slot >= 1) and (Slot <= Length(Owners)) and Entry.Get('connected', true) then
        Owners[Slot - 1] := UTF8String(Entry.Get('playerId', ''));
    end;
end;

function PhoneLaneSnapshot(const Owner: UTF8String): UTF8String;
var
  Message: TJSONObject;
  Players: TJSONArray;
begin
  // Native contexts each consume one lane as slot 1. An empty array clears
  // the previous owner, even when every member of the room is a spectator.
  Message := TJSONObject.Create(['type', 'remote.players.snapshot']);
  try
    Players := TJSONArray.Create;
    Message.Add('players', Players);
    if Owner <> '' then Players.Add(TJSONObject.Create(['slot', 1, 'playerId', Owner]));
    Result := UTF8String(Message.AsJSON);
  finally
    Message.Free;
  end;
end;

end.
