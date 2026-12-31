"""Compare the configured game's phone detector with the companion on identical PCM."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from song_test_units import unit_flags

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('detector', type=Path, help='companion public/usce-pitch.mjs')
    parser.add_argument('--pcm', type=Path, help='also test up to 30 s of raw 48 kHz mono S16LE')
    parser.add_argument('--fpc', default='fpc')
    args = parser.parse_args()
    src = ROOT / 'src'
    tests = ROOT / 'tools/tests'
    with tempfile.TemporaryDirectory(prefix='usce-pitch-') as tmp:
        subprocess.run([
            args.fpc, '-B', '-Si', '-Ciro', '-O2', '-OoNOSTACKFRAME', '-v0',
            '-Fi' + str(src), '-Fi' + str(src / 'base'), '-Fl' + str(ROOT / 'game'),
            '-FU' + tmp, '-FE' + tmp, *unit_flags(src), str(tests / 'phone_pitch_parity.pas')
        ], cwd=src, check=True)
        env = os.environ.copy()
        key = 'PATH' if os.name == 'nt' else ('DYLD_LIBRARY_PATH' if sys.platform == 'darwin' else 'LD_LIBRARY_PATH')
        env[key] = str(ROOT / 'game') + os.pathsep + env.get(key, '')
        exe = Path(tmp) / ('phone_pitch_parity.exe' if os.name == 'nt' else 'phone_pitch_parity')
        command = ['node', tests / 'phone_pitch_parity.mjs', exe, args.detector.resolve(strict=True)]
        if args.pcm:
            command.append(args.pcm.resolve(strict=True))
        subprocess.run(command, cwd=tmp, env=env, check=True)


if __name__ == '__main__':
    main()
