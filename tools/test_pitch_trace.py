"""Run capture-window and gap pitch-trace regression tests without a window.
Requires a configured checkout, FPC and the game shared libraries.
Example: python tools/test_pitch_trace.py --fpc C:/FPC/3.2.2/bin/i386-win32/fpc.exe --library-dir D:/games/uscedev/game
"""
from pathlib import Path
import argparse
import os
import shutil
import subprocess
import tempfile
import sys

from song_test_units import unit_flags

ROOT = Path(__file__).resolve().parents[1]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fpc', default=shutil.which('fpc'))
    parser.add_argument('--library-dir', type=Path, default=ROOT / 'game')
    args = parser.parse_args()
    if not args.fpc:
        parser.error('FPC was not found; pass --fpc')
    with tempfile.TemporaryDirectory(prefix='usce-pitch-trace-') as tmp:
        out = Path(tmp)
        command = [args.fpc, '-B', '-Si', '-Ciro', '-gl', '-v0',
                   '-Fi' + str(ROOT / 'src'), '-Fi' + str(ROOT / 'src/base'),
                   '-FU' + str(out), '-FE' + str(out), '-Fl' + str(args.library_dir.resolve())]
        command += unit_flags(ROOT / 'src')
        env = os.environ.copy()
        env['PATH'] = str(args.library_dir.resolve()) + os.pathsep + env.get('PATH', '')
        if os.name != 'nt':
            key = 'DYLD_LIBRARY_PATH' if sys.platform == 'darwin' else 'LD_LIBRARY_PATH'
            env[key] = str(args.library_dir.resolve()) + os.pathsep + env.get(key, '')
        for name in ('gap_sung_notes_test', 'local_capture_window_test'):
            subprocess.run(command + [str(ROOT / 'tools/tests' / (name + '.pas'))], cwd=ROOT / 'src', check=True)
            exe = out / (name + ('.exe' if os.name == 'nt' else ''))
            subprocess.run([str(exe)], env=env, check=True)

if __name__ == '__main__':
    main()
