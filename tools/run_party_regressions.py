#!/usr/bin/env python3
"""Run the configured Party gameplay and native audio regressions."""

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from song_test_units import unit_flags

ROOT = Path(__file__).resolve().parents[1]
TEST_PROGRAMS = (
    'input_config_test', 'input_roster_test', 'party_configured_restart_test', 'party_hardcore_start_test',
    'party_highscore_policy_test', 'party_phone_identity_test',
    'party_awards_test', 'party_quiz_media_test', 'party_standings_colors_test',
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fpc', default=shutil.which('fpc'))
    parser.add_argument('--library-dir', type=Path, default=ROOT / 'game')
    parser.add_argument('--phone-library', type=Path, help='Run mixed microphone tests against this receiver')
    args = parser.parse_args()
    if not args.fpc:
        parser.error('FPC was not found; pass --fpc')

    source = ROOT / 'src'
    libraries = str(args.library_dir.resolve())
    env = os.environ.copy()
    loader_path = 'PATH' if os.name == 'nt' else ('DYLD_LIBRARY_PATH' if sys.platform == 'darwin' else 'LD_LIBRARY_PATH')
    env[loader_path] = libraries + os.pathsep + env.get(loader_path, '')
    env.setdefault('SDL_AUDIODRIVER', 'dummy')

    with tempfile.TemporaryDirectory(prefix='usce-party-regressions-') as tmp:
        out = Path(tmp)
        env['HOME'] = str(out)
        env['XDG_CONFIG_HOME'] = str(out / 'config')
        env['XDG_DATA_HOME'] = str(out / 'data')
        env['XDG_CACHE_HOME'] = str(out / 'cache')
        common = [args.fpc, '-B', '-Si', '-Ciro', '-gl', '-v0', f'-Fi{source}',
                  f'-Fi{source / "base"}', f'-FU{out}', f'-FE{out}', f'-Fl{libraries}']
        common += unit_flags(source)
        programs = TEST_PROGRAMS + (('mixed_input_pitch_test',) if args.phone_library else ())
        for name in programs:
            print(f'Running {name}', flush=True)
            subprocess.run(common + [str(ROOT / 'tools' / 'tests' / (name + '.pas'))],
                           cwd=source, check=True, timeout=180)
            exe = out / (name + ('.exe' if os.name == 'nt' else ''))
            if name == 'mixed_input_pitch_test':
                for mode in ('normal', 'party'):
                    subprocess.run([str(exe), str(args.phone_library.resolve()), mode],
                                   cwd=out, env=env, check=True, timeout=30)
            else:
                subprocess.run([str(exe)], cwd=out, env=env, check=True, timeout=30)

        subprocess.run([sys.executable, str(ROOT / 'tools' / 'test_party_tempo.py'),
                        '--fpc', args.fpc, '--library-dir', libraries],
                       env=env, check=True, timeout=240)


if __name__ == '__main__':
    main()
