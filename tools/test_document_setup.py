"""Exercise document setup callbacks without starting the graphics backend."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


def methods(unit, start, end):
    source = (ROOT / 'src/screens' / (unit + '.pas')).read_text(encoding='utf-8')
    offset = source.index(start)
    return source[offset:source.index(end, offset)]


class DocumentSetupTests(unittest.TestCase):
    def test_network_and_phone_refresh(self):
        fpc = os.environ.get('USCE_FPC') or shutil.which('fpc')
        if not fpc:
            self.skipTest('Free Pascal is not installed')
        network = methods('UScreenOptionsNetwork', 'procedure TScreenOptionsNetwork.OnShow;',
                          'procedure TScreenOptionsNetwork.UpdateUsernameList')
        names = methods('UScreenName', 'procedure TScreenName.FinishDocumentName;',
                        'procedure TScreenName.FocusDocumentControl')
        program = '''
program Probe;
{$mode delphi}
uses SysUtils, Math, URecentNames;
type
  TMenu = class
    procedure OnShow; virtual;
  end;
  TScreenOptionsNetwork = class(TMenu)
    InsertButton, CurrentWebsiteIndex, CurrentUserIndex, Interaction: integer;
    ID: string;
    No_DLL, HasDocumentUI, InsertVisible: boolean;
    Button: array of record Visible: boolean; end;
    procedure OnShow; override;
    procedure SetOptionVisible(Index: integer; Value: boolean);
  end;
  TScreenName = class
    DocumentUI: TObject;
    DocumentName: TNameEntryState;
    PlayerIndex: integer;
    PlayerNames: array[0..1] of UTF8String;
    procedure FinishDocumentName;
    procedure RefreshPlayerIndex(Count: integer);
  end;
  TStub = class
    function SetHelpID(ID: string): boolean;
    procedure LogError(const Message: string);
  end;
const iWebsiteSlide = 6; iUsernameSlide = 7;
var Help, Log: TStub;
    DataBase: record NetworkUser: array of record
      UserList: array of record Save: boolean; end;
    end; end;
    Network: TScreenOptionsNetwork;
    Setup: TScreenName;
function TStub.SetHelpID(ID: string): boolean; begin Result := true; end;
procedure TStub.LogError(const Message: string); begin raise Exception.Create(Message); end;
procedure TMenu.OnShow; begin end;
function HasWebsiteConfig: boolean; begin Result := Length(DataBase.NetworkUser) > 0; end;
procedure RefreshRemoteSlides; begin end;
procedure ShowInsertWarning(Value: boolean); begin end;
procedure SetWebsiteControlsVisible(Site, Account: boolean); begin end;
procedure SetOptionSelected(Index, Value: integer); begin end;
procedure UpdateUsernameList(Reset: boolean); begin end;
procedure TScreenOptionsNetwork.SetOptionVisible(Index: integer; Value: boolean);
begin
  if Index <> InsertButton then Halt(1);
  InsertVisible := Value;
end;
''' + network + names + '''
begin
  Help := TStub.Create;
  Log := Help;
  Network := TScreenOptionsNetwork.Create;
  Network.HasDocumentUI := true;
  Network.InsertButton := 15;
  Network.InsertVisible := true;
  Network.OnShow;
  if Network.InsertVisible then Halt(2);
  SetLength(DataBase.NetworkUser, 1);
  Network.OnShow;
  if not Network.InsertVisible then Halt(3);
  Network.HasDocumentUI := false;
  Network.InsertButton := 0;
  SetLength(Network.Button, 1);
  Network.OnShow;
  if not Network.Button[0].Visible then Halt(4);
  Network.Free;
  Help.Free;

  Setup := TScreenName.Create;
  with Setup do
  begin
    DocumentUI := Setup;
    DocumentName.Assign('Old');
    PlayerNames[0] := 'Phone';
    RefreshPlayerIndex(2);
    if DocumentName.Value <> 'Phone' then Halt(5);
    PlayerNames[0] := 'Just renamed';
    FinishDocumentName;
    if PlayerNames[0] <> 'Just renamed' then Halt(6);
    DocumentName.TypeText('Local');
    RefreshPlayerIndex(2);
    FinishDocumentName;
    if PlayerNames[0] <> 'Local' then Halt(7);
    PlayerIndex := 1;
    DocumentName.TypeText('Departing');
    RefreshPlayerIndex(1);
    FinishDocumentName;
    if (PlayerIndex <> 0) or (DocumentName.Value <> 'Local') or
       (PlayerNames[0] <> 'Local') then Halt(8);
  end;
  Setup.Free;
end.
'''
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)
            (path / 'probe.pas').write_text(program, encoding='utf-8')
            subprocess.run([fpc, '-Ciro', '-FU.', '-Fu' + str(ROOT / 'src/base'), 'probe.pas'],
                           cwd=path, check=True)
            subprocess.run([path / ('probe.exe' if os.name == 'nt' else 'probe')], check=True)
