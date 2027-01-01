"""Exercise production card mouse dispatch before the inherited Return action."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


class PlayerCardMouseTests(unittest.TestCase):
    def test_card_editors_do_not_submit_setup(self):
        compiler = os.environ.get('USCE_FPC') or shutil.which('fpc')
        if not compiler:
            self.skipTest('Free Pascal is not installed')
        root = Path(__file__).resolve().parents[1]
        production = (root / 'src/screens/UScreenName.pas').read_text()
        geometry = 'function TScreenName.DifficultySegmentRect' + production.split(
            'function TScreenName.DifficultySegmentRect', 1)[1].split(
            '\nend;', 1)[0] + '\nend;\n'
        editor_scale = 'function TScreenName.InlineCardMic' + production.split(
            'function TScreenName.InlineCardMic', 1)[1].split(
            'procedure TScreenName.LayoutMicSelector', 1)[0]
        delay_click = 'function TScreenName.DelayClick(' + production.split(
            'function TScreenName.DelayClick(', 1)[1].split(
            '\nend;', 1)[0] + '\nend;\n'
        method = production.split(
            'function TScreenName.ParseMouse(', 1)[1]
        method = 'function TScreenName.ParseMouse(' + method.split(
            '  if (BtnDown) then', 1)[0] + 'end;\n'
        harness = r'''program CardMouse;
{$mode Delphi}
uses SysUtils, Math;
type
 TPlayerSlotRect = record X,Y,W,H: integer; end;
 TMouseOverRect = record X,Y,W,H: single; end;
 TText = record Text: string; end;
 TButton = object
  Selected, Selectable: boolean;
  Text: array[0..0] of TText;
  Bounds: TMouseOverRect;
  function GetMouseOverArea: TMouseOverRect;
 end;
 TMouseClickAction = (maNone, maLeft, maRight);
 TSlide = class
  Visible: boolean;
  H: single;
  procedure SetSelectOpt(Value: integer);
  function GetMouseOverArea: TMouseOverRect;
  function OnClick(X,Y: single): TMouseClickAction;
 end;
 TBase = class
  Interaction: integer;
  function ParseMouse(MouseButton: integer; BtnDown: boolean; X,Y: integer): boolean; virtual;
 end;
 TMeasurement = class
  Measuring: boolean;
 end;
 TScreenName = class(TBase)
  PlayerIndex, AvatarTarget, AvatarCurrent, LevelIndex, PlayerSelectIID: integer;
  PlayerMic, PlayerMicIID, MicDelta: integer;
  SelectedPlayerCount: integer;
  PlayerNames: array[0..1] of string;
  PlayerAvatars, PlayerLevel: array[0..1] of integer;
  Button: array[0..3] of TButton;
  DelayMeasurement: TMeasurement;
  AvatarArrows: array[0..1] of TObject;
  AvatarsList: array of integer;
  DelayMeasureButton, DelayCancelButton, DelayApplyButton: integer;
  MeasureCalls, CancelCalls, ApplyCalls: integer;
  SelectsS: array[0..1] of TSlide;
  procedure StartDelayMeasurement;
  function DelayClick(X,Y: real): cardinal;
  function AvatarArrowBounds(I:integer): TMouseOverRect;
  procedure ParseInput(Key,Code:integer; Pressed:boolean);
  procedure NameEdited;
  procedure CloseDelayMeasurement;
  procedure ApplyDelayMeasurement;
  function InRegion(X,Y: single; Bounds: TMouseOverRect): boolean;
  procedure StopTextInput;
  procedure ChangeMic(Delta: integer);
  function InteractAt(X,Y: integer): integer;
  function CardRect(I: integer): TPlayerSlotRect;
  function InlineCardMic: boolean;
  function CardEditorScaleY(PlayerID: integer; const Card: TPlayerSlotRect): real;
  function DifficultySegmentRect(PlayerID, Segment: integer): TMouseOverRect;
  procedure RefreshProfile;
  function ParseMouse(MouseButton: integer; BtnDown: boolean; X,Y: integer): boolean; override;
 end;
const SDLK_ESCAPE=27; SDLK_SPACE=32; SDLK_RETURN=13; SDLK_LEFT=1; SDLK_RIGHT=2;
 SDL_BUTTON_LEFT=1; PlayerName=0; PlayerNameIID=2;
 PlayerAvatarIID=3; PlayerColorIID=4; PlayerSelectLevelIID=5;
 PlayerSelectVoiceIID=6; PlayerSelectLevel=0;
var
 Ini: record FixedDifficulty: integer; end;
 ScreenSing: TObject;
 Display: record CurrentScreen: Pointer; end;
 Theme: record Name: record
  AutoPlacePlayerMic: boolean;
  Cards: record Enabled,LevelSegments,EditOutside:boolean; Columns,Rows:integer;
   Panel: record W,H:real; end; end;
  SelectPlayerLevel: record X,Y:real; end;
 end; end;
 ScreenW,ScreenH,Screens,RenderW,RenderH: integer;
 Hit,Calls,LastX,LastY: integer; S:TScreenName;
procedure SetTextInput(Value:boolean); begin end;
function TButton.GetMouseOverArea: TMouseOverRect;
begin Result:=Bounds; end;
procedure TScreenName.StartDelayMeasurement; begin Inc(MeasureCalls); end;
procedure TScreenName.CloseDelayMeasurement; begin Inc(CancelCalls); end;
procedure TScreenName.ApplyDelayMeasurement; begin Inc(ApplyCalls); end;
procedure TSlide.SetSelectOpt(Value:integer); begin end;
function TSlide.GetMouseOverArea: TMouseOverRect;
begin Result.X:=100; Result.Y:=200; Result.W:=40; Result.H:=20; end;
function TSlide.OnClick(X,Y:single): TMouseClickAction;
begin if X < 120 then Result:=maLeft else Result:=maRight; end;
function TBase.ParseMouse(MouseButton:integer; BtnDown:boolean; X,Y:integer):boolean;
begin Inc(Calls);LastX:=X;LastY:=Y;Result:=true;end;
function TScreenName.InteractAt(X,Y:integer):integer;
begin Result:=Hit;end;
function TScreenName.CardRect(I:integer):TPlayerSlotRect;
begin Result.X:=I*100;Result.Y:=0;Result.W:=100;Result.H:=100;end;
procedure TScreenName.RefreshProfile; begin end;
function TScreenName.AvatarArrowBounds(I:integer):TMouseOverRect;
begin Result:=Default(TMouseOverRect);end;
procedure TScreenName.ParseInput(Key,Code:integer; Pressed:boolean); begin end;
procedure TScreenName.NameEdited; begin end;
function TScreenName.InRegion(X,Y: single; Bounds: TMouseOverRect): boolean;
begin
 Result:=(X>=Bounds.X) and (X<=Bounds.X+Bounds.W) and
         (Y>=Bounds.Y) and (Y<=Bounds.Y+Bounds.H);
end;
procedure TScreenName.StopTextInput; begin end;
procedure TScreenName.ChangeMic(Delta:integer); begin MicDelta:=Delta; end;
''' + editor_scale + geometry + delay_click + method + r'''
procedure Check(Value:boolean;const Msg:string);
begin if not Value then raise Exception.Create(Msg);end;
begin
 ScreenW:=1600;ScreenH:=1200;Screens:=1;RenderW:=800;RenderH:=600;
 Theme.Name.Cards.Enabled:=true;Theme.Name.Cards.Columns:=2;
 Theme.Name.Cards.Rows:=1;Theme.Name.Cards.Panel.H:=100;Theme.Name.Cards.Panel.W:=100;
 Theme.Name.SelectPlayerLevel.X:=10;
 S:=TScreenName.Create;S.SelectedPlayerCount:=2;S.SelectsS[0]:=TSlide.Create;
 S.PlayerMic:=1;S.PlayerMicIID:=8;S.SelectsS[1]:=TSlide.Create;
 S.Button[PlayerName].Selectable:=true;S.PlayerSelectIID:=7;
 S.DelayMeasureButton:=1; S.DelayCancelButton:=2; S.DelayApplyButton:=3;
 S.Button[1].Bounds:=S.SelectsS[1].GetMouseOverArea;
 S.Button[2].Bounds:=S.Button[1].Bounds;
 S.Button[3].Bounds:=S.Button[1].Bounds;
 S.Button[3].Bounds.X:=200;
 try
  S.SelectsS[1].Visible:=true;
  S.DelayMeasurement:=TMeasurement.Create;
  try
   Display.CurrentScreen:=@ScreenSing;
   S.DelayMeasurement.Measuring:=true;
   Check(S.DelayClick(105,210)=SDLK_SPACE,'required calibration skip did not map to Space');
   Check(S.DelayClick(210,210)=0,'hidden apply active during measurement');
   S.DelayMeasurement.Measuring:=false;
   Check(S.DelayClick(210,210)=SDLK_RETURN,'required calibration apply did not map to Enter');
   Display.CurrentScreen:=nil;
   S.ParseMouse(1,true,210,420);
   Check((S.CancelCalls=1) and (S.MicDelta=0) and (Calls=0),'calibration cancel activated mic selector');
   S.ParseMouse(1,true,420,420);
   Check((S.ApplyCalls=1) and (Calls=0),'calibration apply submitted setup');
   S.ParseMouse(1,true,40,40);
   Check((S.Interaction=0) and (Calls=0),'modal let card click through');
  finally S.DelayMeasurement.Free; S.DelayMeasurement:=nil; end;
  S.ParseMouse(1,true,210,420);
  Check((Calls=0) and (S.MeasureCalls=0) and (S.Interaction=S.PlayerMicIID) and
    (S.MicDelta=-1),'mic left click did not stay within the mic selector');
  S.ParseMouse(1,true,260,420);
  Check((Calls=0) and (S.Interaction=S.PlayerMicIID) and (S.MicDelta=1),'mic right click submitted setup');
  Hit:=PlayerAvatarIID;S.ParseMouse(1,true,40,40);
  Check((Calls=0) and (S.Interaction=PlayerAvatarIID),'avatar click submitted setup');
  Hit:=PlayerNameIID;S.ParseMouse(1,true,40,40);
  Check((Calls=0) and (S.Interaction=PlayerNameIID),'name click submitted setup');
  S.ParseMouse(1,true,900,700);
  Check(Calls=0,'external name editor submitted setup');
  Hit:=-1;S.ParseMouse(1,true,240,40);
  Check((Calls=0) and (S.PlayerIndex=1) and (S.Interaction=PlayerNameIID),'other card was not selected safely');
  Hit:=PlayerSelectVoiceIID;S.ParseMouse(1,true,240,40);
  Check((Calls=1) and (LastX=240) and (LastY=40),'slide lost native coordinates');
  Theme.Name.Cards.LevelSegments:=true;Theme.Name.SelectPlayerLevel.Y:=50;
  Hit:=PlayerSelectLevelIID;S.ParseMouse(1,true,350,110);
  Check((Calls=1) and (S.LevelIndex=2),'difficulty segment delegated twice');
  Theme.Name.AutoPlacePlayerMic:=true;S.SelectsS[1].H:=20;
  S.ParseMouse(1,true,290,80);
  Check((Calls=1) and (S.LevelIndex=1),'inline mic did not scale difficulty hit area');
  Theme.Name.Cards.EditOutside:=true;
  S.ParseMouse(1,true,40,110);
  Check((Calls=1) and (S.LevelIndex=0),'external difficulty segment submitted setup');
  S.Button[PlayerName].Selectable:=false;Hit:=-1;
  S.ParseMouse(1,true,40,40);
  Check((Calls=1) and (S.PlayerIndex=0) and (S.Interaction=S.PlayerSelectIID),'hidden name editor received focus');
  Theme.Name.Cards.Enabled:=false;Hit:=PlayerNameIID;
  S.ParseMouse(1,true,40,40);Check(Calls=2,'legacy click dispatch changed');
 finally S.SelectsS[1].Free;S.SelectsS[0].Free;S.Free;end;
 WriteLn('PASS: mic selector, card editors, external editor, card selection, slide coordinates, difficulty and legacy dispatch');
end.
'''
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / 'card_mouse.pas'
            source.write_text(harness)
            flags = ['-Px86_64'] if os.name == 'nt' else []
            result = subprocess.run([compiler, '-B', '-Mdelphi', '-Ciro', *flags,
                '-FU' + directory, '-FE' + directory, str(source)],
                capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            subprocess.run([str(source.with_suffix('.exe' if os.name == 'nt' else ''))],
                           check=True, timeout=5)
