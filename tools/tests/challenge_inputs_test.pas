program ChallengeInputsTest;
{$mode objfpc}{$H+}
uses SysUtils, UIni, URecord, URemoteInput;

type
  TTestDevice = class(TAudioInputDevice)
    function Start: boolean; override;
    function Stop: boolean; override;
    function GetVolume: single; override;
    procedure SetVolume(Volume: single); override;
  end;

function TTestDevice.Start: boolean; begin Result := true end;
function TTestDevice.Stop: boolean; begin Result := true end;
function TTestDevice.GetVolume: single; begin Result := 1 end;
procedure TTestDevice.SetVolume(Volume: single); begin end;

var Device: TTestDevice; State: TBooleanDynArray;
procedure CheckCapacity(Expected: integer);
begin
  if AudioInputProcessor.ConsecutiveInputCount <> Expected then
    raise Exception.CreateFmt('Expected %d usable starting slots', [Expected]);
end;

begin
  Ini := TIni.Create;
  Device := TTestDevice.Create;
  try
    SetLength(AudioInputProcessor.DeviceList, 2);
    AudioInputProcessor.DeviceList[0] := Device;
    Device.CfgIndex := -1;
    CheckCapacity(0);
    SetLength(Ini.InputDeviceConfig, 1);
    Device.CfgIndex := 0;
    SetLength(Device.CaptureChannel, 3);
    SetLength(Ini.InputDeviceConfig[0].ChannelToPlayerMap, 4);
    with Ini.InputDeviceConfig[0] do
    begin
      ChannelToPlayerMap[0] := 1;
      ChannelToPlayerMap[1] := 3;
      ChannelToPlayerMap[2] := 4;
      ChannelToPlayerMap[3] := 2; // old fourth channel no longer exists
    end;
    CheckCapacity(1);
    if (AudioInputProcessor.CheckPlayersConfig(4, State) <> 2) or
       not State[3] then raise Exception.Create('Lost the gap or a later singer');
    RemoteInputProcessor.AssignPlayerSlot(1, 'phone', 'singer', 2, 0);
    CheckCapacity(4);
    RemoteInputProcessor.ClearPlayerSlot(1);
    CheckCapacity(1);
    Ini.InputDeviceConfig[0].ChannelToPlayerMap[1] := 1;
    CheckCapacity(0);
    WriteLn('PASS: stale device, phantom channel, sparse slots, phone handoff and duplicate channel');
  finally
    SetLength(AudioInputProcessor.DeviceList, 0);
    Device.Free;
    FreeAndNil(Ini);
  end;
end.
