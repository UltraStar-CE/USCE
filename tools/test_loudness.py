"""Run USCE's actual FFmpeg decoder and SDL disk output with isolated test tones."""
from contextlib import closing
from pathlib import Path
import math
import os
import shutil
import sqlite3
import struct
import subprocess
import sys
import tempfile
import wave

from song_test_units import unit_flags

ROOT = Path(__file__).resolve().parents[1]
RATE = 44100


def tone(path, level, channel):
    with wave.open(str(path), 'wb') as audio:
        audio.setparams((2, 2, RATE, 0, 'NONE', ''))
        pcm = bytearray()
        for i in range(RATE):
            sample = round(level * math.sin(math.tau * 1000 * i / RATE))
            pcm.extend(struct.pack('<hh', sample if channel == 0 else 0,
                                   sample if channel == 1 else 0))
        audio.writeframes(pcm * 10)


def test(out):
    source = ROOT / 'src'
    library = str(ROOT / 'game')
    (out / 'languages').mkdir()
    command = ['fpc', '-B', '-Si', '-Ciro', '-gl', '-v0', '-Fi' + str(source),
               '-Fi' + str(source / 'base'), '-FU' + str(out), '-FE' + str(out),
               '-Fl' + library, *unit_flags(source), str(ROOT / 'tools/tests/loudness_test.pas')]
    subprocess.run(command, cwd=source, check=True)
    env = os.environ.copy()
    key = 'PATH' if os.name == 'nt' else ('DYLD_LIBRARY_PATH' if sys.platform == 'darwin' else 'LD_LIBRARY_PATH')
    env[key] = library + os.pathsep + env.get(key, '')
    capture = out / 'output.raw'
    env.update(SDL_AUDIODRIVER='disk', SDL_DISKAUDIOFILE=str(capture))
    exe = out / ('loudness_test.exe' if os.name == 'nt' else 'loudness_test')
    song, backing = out / "singer's mix.wav", out / 'karaoke.wav'
    if os.name == 'posix':
        (out / 'Song1x.wav').write_bytes(b'decoy')
        literal = out / 'Song2?*.wav'
        literal.write_bytes(b'literal')
        for missing in ('Song1?.wav', 'Song1*.wav'):
            subprocess.run([exe, '--stamp', out / missing, literal], env=env, check=True)
    tone(song, 8192, 0)
    tone(backing, 4096, 1)
    cache = out / 'Loudness.db'

    def play(mode, path=song, pair=False, preview=False, snapshot=None, disk=False):
        args = [exe, path, str(mode), ROOT / 'game/sounds']
        if pair:
            args.append(backing)
        if preview:
            args.append('--disk-preview' if disk else '--preview')
            if snapshot:
                args.append(snapshot)
        subprocess.run(args, cwd=out, env=env, check=True, timeout=20)
        frames = list(struct.iter_unpack('=hh', capture.read_bytes()))
        start = next(i for i, samples in enumerate(frames) if abs(samples[0]) > 50)

        def peak(seconds, channel=0):
            pos = start + round(seconds * RATE)
            samples = [frame[channel] for frame in frames[pos:pos + RATE // 10]]
            # The 1 kHz sine changes smoothly even when peaks saturate.
            # A signed 16-bit wrap introduces a step of about 64,000.
            assert max(abs(a - b) for a, b in zip(samples, samples[1:])) < 12000
            return max(map(abs, samples))
        return peak

    for mode in (0, 1):
        assert abs(play(mode)(2) - 8192) < 20
        assert not cache.exists()
    if shutil.which('ffmpeg'):
        for gain, expected in (('-6.02 dB', 4096), ('0 dB', 8192)):
            tagged = out / 'tagged.flac'
            subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', song, '-metadata',
                            'REPLAYGAIN_TRACK_GAIN=' + gain, tagged], check=True)
            measured = play(2, tagged)
            print('tag', gain, measured(0), measured(2.4), 'cache', cache.exists(), flush=True)
            assert abs(measured(2.4) - expected) < 70
            assert not cache.exists()
        hot = out / 'hot.wav'
        tone(hot, 29000, 0)
        subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', hot, '-metadata',
                        'REPLAYGAIN_TRACK_GAIN=+3 dB', tagged], check=True)
        assert play(2, tagged)(2.4) == 32768
    p = play(2, pair=True)
    with closing(sqlite3.connect(cache)) as db:
        rows = db.execute('select path, lufs, peak from loudness_v1').fetchall()
    print('measurements', rows, 'output', [(p(t), p(t, 1)) for t in (0, 0.8, 2.4, 3.25, 3.9, 4.55)])
    assert len(rows) == 1 and Path(rows[0][0]) == song
    assert abs(rows[0][1] + 15.05) < 0.1 and abs(rows[0][2] - 0.25) < 1e-5
    target = 8192 * 10 ** ((-18 - rows[0][1]) / 20)
    assert p(0) > p(0.6) > p(2.4)
    for t, left, right in ((2.4, 1, 0), (3.25, 0.5, 0.25), (3.9, 0, 0.5), (4.55, 1, 0)):
        assert abs(p(t) - target * left) < 95 and abs(p(t, 1) - target * right) < 95
    # A different cached reading proves a second process used the database.
    with closing(sqlite3.connect(cache)) as db:
        db.execute('update loudness_v1 set lufs=-12')
        db.commit()
    assert abs(play(2, preview=True)(2.4) - 4106) < 95
    tone(song, 4096, 0)
    os.utime(song, (song.stat().st_atime, song.stat().st_mtime + 10))
    assert abs(play(2, preview=True)(2.4) - target) < 95
    # A same-size replacement between snapshot loading and analysis must
    # neither borrow the replacement's cache entry nor save stale readings.
    old = out / 'old.wav'
    tone(old, 8192, 0)
    os.utime(old, (old.stat().st_atime, song.stat().st_mtime - 20))
    assert abs(play(2, song, preview=True, snapshot=old)(2.4) - 8192) < 20
    replacement = out / 'replacement.wav'
    tone(replacement, 4096, 0)
    assert abs(play(2, replacement, preview=True, snapshot=old, disk=True)(2.4) - 8192) < 20
    with closing(sqlite3.connect(cache)) as db:
        assert not db.execute('select 1 from loudness_v1 where path=?', (str(replacement),)).fetchone()
    # The cache is optional. Playback should still normalize if it cannot be opened.
    cache.rename(out / 'previous.db')
    cache.mkdir()
    assert abs(play(2)(2.4) - target) < 95
    # A quiet vocal track can boost an already loud backing track past full scale.
    tone(backing, 29000, 1)
    assert play(2, pair=True)(3.9, 1) == 32768
    # The original is no longer decodable. Only the snapshot can be used.
    original = out / 'unreadable.wav'
    original.write_bytes(bytes(song.stat().st_size))
    os.utime(original, ns=(song.stat().st_atime_ns, song.stat().st_mtime_ns))
    for disk in (False, True):
        peak = play(2, original, preview=True, snapshot=song, disk=disk)
        assert abs(peak(2.4) - target) < 95
    print('Loudness, cache reuse, invalidation, unavailable cache, gain ramp and K mix passed')


if __name__ == '__main__':
    with tempfile.TemporaryDirectory(prefix='usce-volume-') as tmp:
        test(Path(tmp))
