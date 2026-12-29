"""Run the startup directory reader with the native Linux or Darwin RTL."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


@unittest.skipUnless(sys.platform in ('linux', 'darwin'), 'Unix directory reader')
class SongDirectoryTests(unittest.TestCase):
    def test_native_entries_and_unknown_type_fallback(self):
        fpc = os.environ.get('USCE_FPC') or shutil.which('fpc')
        if not fpc:
            self.skipTest('Free Pascal is not installed')
        source = (Path(__file__).resolve().parents[1] / 'src/base/USongs.pas').read_text()
        start = source.index('function NextSongEntry(')
        reader = source[start:source.index('{$ENDIF}', start)]
        probe = """program Probe; {$mode Delphi}
uses BaseUnix, UnixType, SysUtils, StrUtils;
""" + reader + """
var Handle: PDir; Name, Root: RawByteString; IsDir: boolean;
begin
  Root := 'songs';
  Handle := fpOpenDir(Root);
  if Handle = nil then Halt(1);
  try
    while NextSongEntry(Handle, Root, Name, IsDir) do
      WriteLn(Ord(IsDir), ' ', Name);
  finally fpCloseDir(Handle^); end;
end.
"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / 'songs'
            root.mkdir()
            for name in ['Album', '.hidden']:
                (root / name).mkdir()
            for name in ['曲.txt', 'other.TXT', '.hidden.txt', 'audio.mp3']:
                (root / name).touch()
            os.mkfifo(root / 'pipe.txt')
            for name, target in [('file.txt', '曲.txt'), ('link', 'Album'),
                                 ('broken.txt', 'missing'), ('special.txt', 'pipe.txt')]:
                (root / name).symlink_to(target)
            for fallback in (False, True):
                with self.subTest(fallback=fallback):
                    code = probe
                    if fallback:
                        self.assertIn('case Entry^.d_type of', code)
                        code = code.replace('case Entry^.d_type of', 'case DT_UNKNOWN of')
                    (Path(tmp) / 'probe.pas').write_text(code)
                    subprocess.run([fpc, 'probe.pas'], cwd=tmp, check=True)
                    lines = subprocess.check_output(['./probe'], cwd=tmp).decode().splitlines()
                    self.assertCountEqual(lines, ['1 Album', '1 link', '0 曲.txt', '0 file.txt'])


if __name__ == '__main__':
    unittest.main()
