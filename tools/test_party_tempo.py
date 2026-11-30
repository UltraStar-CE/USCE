"""Exercise the Party tempo clock and PCM processor with synthetic audio."""
from pathlib import Path
import argparse
import os
import shutil
import subprocess
import tempfile
import math
import struct
import wave

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fpc', default=shutil.which('fpc'))
    parser.add_argument('--library-dir', type=Path, default=ROOT / 'game')
    args = parser.parse_args()
    if not args.fpc:
        parser.error('FPC was not found; pass --fpc')

    with tempfile.TemporaryDirectory(prefix='usce-party-tempo-') as tmp:
        out = Path(tmp)
        library = str(args.library_dir.resolve())
        source = ROOT / 'src'
        rate = 44100
        second = b''.join(struct.pack('<h', round(20000 * math.sin(2 * math.pi * 440 * i / rate)))
                          for i in range(rate))
        for name, length in [('long.wav', 30), ('short.wav', 12)]:
            with wave.open(str(out / name), 'wb') as fixture:
                fixture.setparams((1, 2, rate, 0, 'NONE', ''))
                fixture.writeframes(second * length)
        command = [args.fpc, '-B', '-Si', '-Ciro', '-gl', '-v0',
                   '-Fi' + str(source), '-Fi' + str(source / 'base'),
                   '-FU' + str(out), '-FE' + str(out), '-Fl' + library]
        if os.name == 'nt':
            command += ['-Px86_64', '-WC']
        directories = sorted({p.parent for p in source.rglob('*.pas')
            if 'ctypes' not in p.parts and not any(
                part.startswith('ffmpeg-') and part != 'ffmpeg-8.0' for part in p.parts)})
        command += ['-Fu' + str(p) for p in directories]
        command += [str(ROOT / 'tools/tests/party_tempo_test.pas')]
        subprocess.run(command, cwd=source, check=True)
        env = os.environ.copy()
        search_path = 'PATH' if os.name == 'nt' else 'LD_LIBRARY_PATH'
        env[search_path] = library + os.pathsep + env.get(search_path, '')
        env['SDL_AUDIODRIVER'] = 'dummy'
        exe = out / ('party_tempo_test.exe' if os.name == 'nt' else 'party_tempo_test')
        subprocess.run([str(exe), str(out / 'long.wav'), str(out / 'short.wav')],
                       env=env, timeout=30, check=True)


if __name__ == '__main__':
    main()
