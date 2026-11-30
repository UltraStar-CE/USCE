"""Exercise the Party tempo clock and PCM processor with synthetic audio."""
from pathlib import Path
import argparse
import os
import shutil
import subprocess
import tempfile
import math
import statistics
import struct
import wave

ROOT = Path(__file__).resolve().parents[1]
SAMPLE_RATE = 44100  # SDL playback's requested stereo S16 output format
CHORD = (((330, 6500), (550, 4000)), ((440, 12000), (660, 5000)))


def chord_second():
    pcm = bytearray()
    for i in range(SAMPLE_RATE):
        phase = math.tau * i / SAMPLE_RATE
        accent = 0.65 + 0.35 * math.cos(2 * phase)
        channels = [round(accent * sum(level * math.sin(hz * phase) for hz, level in tones))
                    for tones in CHORD]
        pcm.extend(struct.pack('<hh', *channels))
    return bytes(pcm)


def verify_capture(path, tempo):
    frames = list(struct.iter_unpack('=hh', path.read_bytes()))
    active = [i for i, (left, right) in enumerate(frames) if max(abs(left), abs(right)) > 100]
    if not active or active[-1] - active[0] < 2 * SAMPLE_RATE:
        raise AssertionError(f'{tempo:.2f}x: SDL did not capture two seconds of stereo PCM')
    # The chord is sustained, with a smooth accent every half-second in song time.
    hop = SAMPLE_RATE // 100
    beats = []
    above = False
    for start in range(active[0], active[-1] - hop, hop):
        mean_amplitude = sum(abs(frame[1]) for frame in frames[start:start + hop]) / hop
        if not above and mean_amplitude > 4000:
            beats.append(start)
            above = True
        elif mean_amplitude < 3100:
            above = False
    if len(beats) < 4:
        raise AssertionError(f'{tempo:.2f}x: SDL capture is missing chord accents')
    beat_period = statistics.median(b - a for a, b in zip(beats, beats[1:])) / SAMPLE_RATE
    if abs(beat_period - 0.5 / tempo) > 0.025:
        raise AssertionError(f'{tempo:.2f}x: accent spacing was {beat_period:.3f} s')
    print(f'{tempo:.2f}x SDL accent spacing: {beat_period:.3f} s', flush=True)
    # Take one second in the middle to exclude startup and shutdown. The fixture has
    # only low frequencies, so taking every eighth sample suffices for the spectrum.
    start = (active[0] + active[-1] - SAMPLE_RATE) // 2
    samples = frames[start:start + SAMPLE_RATE:8]
    for channel, tones in enumerate(CHORD):
        values = [frame[channel] for frame in samples]
        weights = [0.5 - 0.5 * math.cos(math.tau * i / len(values)) for i in range(len(values))]
        windowed = [value * weight for value, weight in zip(values, weights)]

        def amplitude(frequency):
            angle = math.tau * frequency * 8 / SAMPLE_RATE
            real = sum(value * math.cos(angle * i) for i, value in enumerate(windowed))
            imag = sum(value * math.sin(angle * i) for i, value in enumerate(windowed))
            return 2 * math.hypot(real, imag) / sum(weights)

        measured = []
        for frequency, level in tones:
            peak = max(range(frequency - 4, frequency + 5), key=amplitude)
            strength = amplitude(peak)
            shifted = amplitude(round(frequency * tempo))
            if abs(peak - frequency) > 3 or strength < 0.15 * level or strength < 3 * shifted:
                raise AssertionError(
                    f'{tempo:.2f}x channel {channel + 1}: expected {frequency} Hz, '
                    f'found {peak} Hz at {strength:.0f} PCM (resampled pitch at {shifted:.0f})'
                )
            measured.append(f'{peak} Hz')
        print(f'{tempo:.2f}x SDL channel {channel + 1}: {", ".join(measured)}', flush=True)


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
        second = chord_second()
        for name, length in [('long.wav', 30), ('short.wav', 12)]:
            with wave.open(str(out / name), 'wb') as fixture:
                fixture.setparams((2, 2, SAMPLE_RATE, 0, 'NONE', ''))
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
        playback = [str(exe), str(out / 'long.wav'), str(out / 'short.wav')]
        subprocess.run(playback, env=env, timeout=30, check=True)
        env['SDL_AUDIODRIVER'] = 'disk'
        for tempo in (115, 85):
            capture = out / f'capture-{tempo}.raw'
            env['SDL_DISKAUDIOFILE'] = str(capture)
            subprocess.run([*playback, str(tempo)], env=env, timeout=30, check=True)
            verify_capture(capture, tempo / 100)


if __name__ == '__main__':
    main()
