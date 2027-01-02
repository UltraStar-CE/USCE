"""Check the Manager folder argument without launching an external program."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


class ExternalSongEditorTests(unittest.TestCase):
    def test_manager_folder(self):
        fpc = os.environ.get('USCE_FPC') or shutil.which('fpc')
        if not fpc:
            self.skipTest('Free Pascal is not installed')
        root = Path(__file__).resolve().parents[1]
        source = (root / 'src/base/UExternalSongTools.pas').read_text(encoding='utf-8')
        start = source.index('function ManagerFolderArgument')
        end = source.index('procedure OpenExternalSongEditor', start)
        program = 'program Probe; {$mode delphi} uses SysUtils;\n' + source[start:end] + r'''
begin
  {$ifdef MSWINDOWS}
  if ManagerFolderArgument('D:\') <> 'D:\' then Halt(1);
  if ManagerFolderArgument('D:\My Songs\') <> 'D:\My Songs' then Halt(2);
  if ManagerFolderArgument('D:\My Songs') <> 'D:\My Songs' then Halt(3);
  if ManagerFolderArgument('\\server\My Songs\') <> '\\server\My Songs' then Halt(4);
  {$else}
  if ManagerFolderArgument('/') <> '/' then Halt(1);
  if ManagerFolderArgument('/My Songs/') <> '/My Songs' then Halt(2);
  if ManagerFolderArgument('/My Songs') <> '/My Songs' then Halt(3);
  {$endif}
end.
'''
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)
            (path / 'probe.pas').write_text(program, encoding='utf-8')
            subprocess.run([fpc, '-Ciro', 'probe.pas'], cwd=path, check=True)
            subprocess.run([path / ('probe.exe' if os.name == 'nt' else 'probe')], check=True)
