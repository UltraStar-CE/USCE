"""Test loaded-song scoring boundaries, final lyric lines and medley updates.
Requires a configured checkout, FPC and the game shared libraries.
"""
from pathlib import Path
import argparse
import os
import shutil
import subprocess
import tempfile

from song_test_units import unit_flags

ROOT = Path(__file__).resolve().parents[1]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fpc', default=shutil.which('fpc'))
    parser.add_argument('--library-dir', type=Path, default=ROOT / 'game')
    args = parser.parse_args()
    if not args.fpc:
        parser.error('FPC was not found; pass --fpc')
    with tempfile.TemporaryDirectory(prefix='usce-completion-') as tmp:
        out = Path(tmp)
        command = [args.fpc, '-B', '-Si', '-Ciro', '-gl', '-v0',
                   '-Fi' + str(ROOT / 'src'), '-Fi' + str(ROOT / 'src/base'),
                   '-FU' + str(out), '-FE' + str(out), '-Fl' + str(args.library_dir.resolve())]
        command += unit_flags(ROOT / 'src')
        env = os.environ.copy()
        env['PATH'] = str(args.library_dir.resolve()) + os.pathsep + env.get('PATH', '')
        if os.name != 'nt':
            env['LD_LIBRARY_PATH'] = str(args.library_dir.resolve()) + os.pathsep + env.get('LD_LIBRARY_PATH', '')
        for name in ('song_paths_test', 'song_completion_test', 'song_clipping_test', 'note_lane_visibility_test',
                     'seek_scoring_test', 'playlist_missing_test', 'playlist_filename_test',
                     'playlist_delimiter_test', 'lyric_search_test', 'lockdown_launch_test'):
            subprocess.run(command + [str(ROOT / 'tools/tests' / (name + '.pas'))], cwd=ROOT / 'src', check=True)
            exe = out / (name + ('.exe' if os.name == 'nt' else ''))
            if name == 'lockdown_launch_test':
                for options in ([], ['-askplayers'], ['-showscores']):
                    subprocess.run([str(exe), *options], cwd=out, env=env, check=True)
                folder = out / 'party songs'
                folder.mkdir()
                other = out / 'other'
                other.mkdir()
                (out / 'installed').mkdir()
                if os.name == 'nt':
                    for flag, key in (('-song', 'song'), ('-scorefile', 'score')):
                        for root in ('\\', '/'):
                            result = subprocess.check_output(
                                [str(exe), flag, root + 'root-test.txt'], cwd=out, env=env, text=True)
                            if f"{key}={out.anchor}root-test.txt" not in result.splitlines():
                                raise AssertionError((flag, root, result))
                for options, expected in (
                    (['-Song', 'party songs/song.txt'], f"song={folder / 'song.txt'}"),
                    (['-SCOREFILE', 'scores.db'], f"score={out / 'scores.db'}"),
                    (['-songpath', other.name, '-songpath', folder.name, '-song', 'song.txt'],
                     f"song={out / 'song.txt'}"),
                    (['-scorefile', str(other / 'scores.db')], f"score={other / 'scores.db'}"),
                    (['-scorefile', ':memory:'], 'score=:memory:'),
                    (['-scorefile', 'file:test?mode=memory'], 'score=file:test?mode=memory'),
                ):
                    result = subprocess.check_output([str(exe), *options], cwd=out, env=env, text=True)
                    if expected not in result.splitlines():
                        raise AssertionError((options, result))
                for options, folders in (
                    (['-window'], []),
                    (['-SongPath', folder.name], [folder.name]),
                    (['-songpath', str(other), '-window', '-SONGPATH', folder.name],
                     [other.name, folder.name]),
                    (['-songpath', folder.name, '-songpath', other.name, '-songpath', folder.name],
                     [folder.name, other.name, folder.name]),
                ):
                    result = subprocess.check_output([str(exe), *options], cwd=out, env=env, text=True)
                    actual = [line[7:] for line in result.splitlines() if line.startswith('folder=')]
                    if actual != folders or 'error=\n' not in result:
                        raise AssertionError((options, result))
                for options, expected in (
                    (['-songpath'], 'Missing value'),
                    (['-songpath', ''], 'Missing value'),
                    (['-songpath', '-window'], 'Missing value'),
                    (['-SongPath', 'missing'], 'Folder not found'),
                    (['-songpath', other.name, '-songpath', 'missing'], 'Folder not found'),
                    (['-songpath', 'missing', '-songpath', other.name], 'Folder not found'),
                    (['-songpath', other.name, '-songpath'], 'Missing value'),
                    (['-song', 'chart.txt', '-songpath', '.'], 'cannot be combined'),
                ):
                    result = subprocess.check_output([str(exe), *options], cwd=out, env=env, text=True)
                    if expected not in result or 'exclusive launch rejected' not in result:
                        raise AssertionError((options, result))
            else:
                subprocess.run([str(exe), str(out)], env=env, check=True)

if __name__ == '__main__':
    main()
