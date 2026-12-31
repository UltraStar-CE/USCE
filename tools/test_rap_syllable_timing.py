from array import array
import json
import math
from pathlib import Path
import random
import subprocess
import sys
import tempfile
import unittest
import wave

from rap_syllable_timing import compare, syllable_peaks


RATE = 8000
EXPECTED = [0.20, 0.39, 0.64, 0.82]
SCRIPT = Path(__file__).with_name('rap_syllable_timing.py')


def voices(centers, amplitude=9000, pitch=155, rate=RATE):
    rng = random.Random(539)
    return [
        round(sum(amplitude * math.exp(-((i / rate - center) / 0.042) ** 2) for center in centers)
              * (math.sin(2 * math.pi * pitch * i / rate) + 0.25 * math.sin(4 * math.pi * pitch * i / rate)))
        + rng.randrange(-90, 91)
        for i in range(rate)
    ]


def voiced_holds(events):
    samples = []
    for i in range(RATE):
        time = i / RATE
        envelope = sum(max(0, min((time - start) / 0.01, 1, (end - time) / 0.03))
                       for start, end in events)
        samples.append(round(9000 * envelope * math.sin(2 * math.pi * 155 * time)))
    return samples


class RapSyllableTimingTests(unittest.TestCase):
    def test_synthetic_takes(self):
        cases = [
            ('on time', voices(EXPECTED), (4, 0, 0)),
            ('early', voices([time - 0.085 for time in EXPECTED]), (0, 4, 4)),
            ('late', voices([time + 0.085 for time in EXPECTED]), (0, 4, 4)),
            ('one missing', voices(EXPECTED[:2] + EXPECTED[3:]), (3, 1, 0)),
            ('one extra', voices(EXPECTED + [0.52]), (4, 0, 1)),
            ('different pitch, same rhythm', voices(EXPECTED, pitch=220), (4, 0, 0)),
            ('quiet bleed', voices(EXPECTED, amplitude=100), (0, 4, 0)),
            ('sustained hum', [round(3000 * math.sin(2 * math.pi * 155 * i / RATE)) for i in range(RATE)],
             (0, 4, 0)),
        ]
        for name, audio, expected in cases:
            with self.subTest(take=name):
                result = compare(EXPECTED, syllable_peaks(audio, RATE), 0.045)
                self.assertEqual(tuple(map(len, result.values())), expected)

    def test_dense_phrase_with_and_without_leading_silence(self):
        # The quietest fifth of this phrase still contains voiced sound.
        samples = [round(9000 * (0.72 - 0.28 * math.cos(2 * math.pi * 5 * i / RATE))
                         * math.sin(2 * math.pi * 200 * i / RATE)) for i in range(RATE)]
        for padding in (0, RATE // 2):
            with self.subTest(padding=padding):
                times = syllable_peaks([0] * padding + samples, RATE)
                self.assertEqual(len(times), 5)
                for i, t in enumerate(times):
                    self.assertAlmostEqual(t - padding / RATE, 0.10 + 0.20 * i, delta=0.03)

    def test_stronger_vowel_after_a_voiced_consonant(self):
        samples = []
        for i in range(RATE):
            t = i / RATE
            gain = max(0, min((t - 0.16) * 10, 0.6 - (t - 0.22) * 1.5),
                       min(0.51 + (t - 0.28) * 7, 1 - (t - 0.35) * 10))
            samples.append(round(9000 * gain * math.sin(2 * math.pi * 200 * t)))
        times = syllable_peaks(samples, RATE)
        self.assertEqual(len(times), 1)
        self.assertAlmostEqual(times[0], 0.35, delta=0.03)

    def test_offsets_are_signed_and_relative_to_clip_start(self):
        result = compare([0.2, 0.5], [0.17, 0.54], 0.05)
        self.assertEqual([match['offset_ms'] for match in result['matches']], [-30.0, 40.0])

    def test_held_voiced_peak_survives_without_split(self):
        for duration in (0.08, 0.16, 0.30):
            with self.subTest(duration=duration):
                peaks = syllable_peaks(voiced_holds([(0.2, 0.24 + duration)]), RATE)
                self.assertEqual(len(peaks), 1)
                self.assertTrue(0.20 < peaks[0] < 0.24 + duration)

    def test_hold_time_survives_small_gain_drift(self):
        for end in (0.50, 0.80):
            samples = voiced_holds([(0.20, end)])
            times = []
            for drift in (-0.05, 0, 0.05):
                take = [round(x * (1 + drift * (i / RATE - 0.20) / (end - 0.20)))
                        for i, x in enumerate(samples)]
                peaks = syllable_peaks(take, RATE)
                self.assertEqual(len(peaks), 1)
                times.extend(peaks)
            self.assertLessEqual(max(times) - min(times), 0.065)

    def test_separate_held_and_short_peaks_across_a_dip(self):
        peaks = syllable_peaks(voiced_holds([(0.16, 0.40), (0.48, 0.57)]), RATE)
        self.assertEqual(len(peaks), 2)
        self.assertTrue(0.16 < peaks[0] < 0.40)
        self.assertTrue(0.48 < peaks[1] < 0.57)

    def test_alignment_chooses_nearest_when_only_one_peak_can_match(self):
        result = compare([0.20, 0.30], [0.26], 0.065)
        self.assertEqual(result['matches'], [{'expected_s': 0.30, 'detected_s': 0.26, 'offset_ms': -40.0}])
        self.assertEqual(result['missed_s'], [0.20])
        self.assertEqual(result['extra_s'], [])
        result = compare([0.30], [0.25, 0.31], 0.065)
        self.assertEqual(result['matches'][0]['detected_s'], 0.31)
        self.assertEqual(result['extra_s'], [0.25])

    def test_alignment_preserves_match_count_at_the_tolerance_boundary(self):
        # Matching 0.26 to the closer 0.30 would leave 0.365 unmatched.
        result = compare([0.20, 0.30], [0.26, 0.365], 0.065)
        self.assertEqual([match['offset_ms'] for match in result['matches']], [60.0, 65.0])
        self.assertEqual(result['missed_s'], [])
        self.assertEqual(result['extra_s'], [])

    def test_wav_to_json_at_recording_sample_rate(self):
        rate = 48000
        pcm = array('h', voices(EXPECTED, rate=rate))
        if sys.byteorder != 'little':
            pcm.byteswap()
        with tempfile.TemporaryDirectory() as folder:
            wav_path = Path(folder) / 'mic recording.wav'
            with wave.open(str(wav_path), 'wb') as wav:
                wav.setparams((1, 2, rate, 0, 'NONE', 'not compressed'))
                wav.writeframes(pcm.tobytes())
            run = subprocess.run([sys.executable, str(SCRIPT), str(wav_path), '0.82', '0.39', '0.20', '0.64',
                                  '--tolerance-ms', '45'], capture_output=True, text=True, check=True)
            result = json.loads(run.stdout)
            self.assertEqual([event['expected_s'] for event in result['matches']], EXPECTED)
            self.assertTrue(all(abs(event['offset_ms']) <= 15 for event in result['matches']))
            self.assertEqual(result['extra_s'], [])
            self.assertEqual(result['missed_s'], [])

            wav_path.write_bytes(wav_path.read_bytes()[:-2])
            run = subprocess.run([sys.executable, str(SCRIPT), str(wav_path), '0.2'],
                                 capture_output=True, text=True)
            self.assertEqual(run.returncode, 2)
            self.assertIn('WAV data is truncated', run.stderr)


if __name__ == '__main__':
    unittest.main()
