"""Check Syncer port discovery and search without accessing a user's Syncer."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


class SyncerTests(unittest.TestCase):
    def test_auto_port_and_query(self):
        fpc = os.environ.get('USCE_FPC') or shutil.which('fpc')
        if not fpc:
            self.skipTest('Free Pascal is not installed')
        base = Path(__file__).resolve().parents[1] / 'src/base'
        source = (base / 'USyncerWeb.pas').read_text(encoding='utf-8')
        songs = (base / 'USongs.pas').read_text(encoding='utf-8')
        probe = '''program Probe; {$mode Delphi}{$H+}
uses SysUtils, StrUtils;
type
''' + songs[songs.index('  TSongFilter ='):songs.index('  TSongFilterMask =')] + '''
const Prefix = '2026-12-01 [INFO] [webserver.py:381, MainThread] ';
      Start = Prefix + 'Webserver is now running on http://127.0.0.1:';
var FRows: TSongFilterRows;
''' + source[source.index('function LoggedPort'):source.index('function RunningSyncerPort')] + \
            source[source.index('  function SearchText:'):source.index('  function MatchesFields:')] + '''
begin
  if LoggedPort(Start + '40000' + #10 + Start + '56443' + #13#10) <> 56443 then Halt(1);
  if LoggedPort(Start + '56443' + #10 + Prefix + 'Webserver was stopped.') <> 0 then Halt(2);
  if LoggedPort(Start + '65536') <> 0 then Halt(3);
  if LoggedPort('[INFO] [song.py:12] Webserver is now running on http://127.0.0.1:1234') <> 0 then Halt(4);
  SetLength(FRows, 3);
  FRows[0].Kind := fltArtist; FRows[0].Query := 'Band, ';
  FRows[1].Kind := fltLanguage; FRows[1].Query := 'English, German';
  FRows[2].Kind := fltTitle; FRows[2].Query := 'Moon';
  if SearchText <> 'Band Moon' then Halt(5);
end.
'''
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)
            (path / 'probe.pas').write_text(probe, encoding='utf-8')
            subprocess.run([fpc, '-Ciro', 'probe.pas'], cwd=path, check=True)
            subprocess.run([str(path / ('probe.exe' if os.name == 'nt' else 'probe'))],
                           cwd=path, check=True, timeout=10)
