import io
import struct
import unittest

import numpy as np
import engine


class TestWorker(unittest.TestCase):
    @unittest.skipUnless((engine.ROOT / "wordsync.py").exists(), "optional WordSync module")
    def test_fragments(self):
        groups = list(engine.chart_words([" He", "llo", "~", " Fuß", "ball "]))
        self.assertEqual(groups, [("Hello", [0, 0, 1, 1, 1]),
                                  ("Fußball", [3, 3, 3, 3, 4, 4, 4, 4])])

    def test_timing(self):
        from unittest.mock import patch
        from types import SimpleNamespace
        word = SimpleNamespace(letters=[.4, .44, .6, .7], start=.4, end=.9, score=-2)
        wave = np.ones((44100, 2), "f")
        with patch.object(engine, "align", return_value=[(word, [0, 0, 1, 1])]) as align:
            marks = engine.timing(wave, "0.4\t1\tab\tcd\t~").reshape(-1, 3)
            self.assertEqual(align.call_args.args[2], .4)
            np.testing.assert_allclose(marks[:, 0], [.4, .6, 0])
        self.assertEqual(engine.timing(wave * 0, "0.4\t1\ta"), [])

    def test_rap_timing(self):
        from unittest.mock import patch
        from types import SimpleNamespace
        x = np.arange(44100) / 44100
        voice = np.repeat((.2 * np.sin(2*np.pi*220*x))[:, None], 2, axis=1)
        word = SimpleNamespace(start=.3, end=.6, score=-1)
        with patch.object(engine, "align", return_value=[(word, [0])]) as aligned:
            def evaluate(samples, ms):
                return engine.request(6, 44100, samples, f"100000\t{ms}:test")[0]
            self.assertEqual(evaluate(voice, 300), 100)
            self.assertEqual(len(aligned.call_args.args), 2)
            self.assertEqual(evaluate(voice, 410), 50)
            self.assertEqual(evaluate(voice, 500), 0)
            self.assertEqual(evaluate(voice * .2, 300), 0)
            self.assertEqual(evaluate(voice * 0, 300), 0)
            noise = np.random.default_rng(42).uniform(-.3, .3, voice.shape)
            self.assertEqual(evaluate(noise, 300), 0)
            word.score = -6
            self.assertEqual(evaluate(voice, 300), 0)

    def test_pitch(self):
        for hz, tone in ((220, 21), (440, 33)):
            x = np.arange(44100) / 44100
            sound = np.sin(2 * np.pi * hz * x).astype("f")
            contour = engine.pitch(np.column_stack([sound, sound]))
            self.assertAlmostEqual(float(np.median(contour)), tone, delta=.15)
        self.assertTrue((engine.pitch(np.zeros((44100, 2), "f")) < -50).all())

    def test_contour_only(self):
        wave = np.zeros((48000, 2), "f")
        answer = engine.request(3, 48000, wave, "")
        contour = engine.request(5, 48000, wave, "")
        self.assertEqual(len(contour), 101)
        np.testing.assert_array_equal(answer[2:103], contour)

    def test_partial_header(self):
        with self.assertRaises(struct.error):
            engine.serve(io.BytesIO(b"X"), io.BytesIO())

    def test_oversize(self):
        with self.assertRaises(ValueError):
            engine.serve(io.BytesIO(struct.pack("<4I", 1, 44100, 44100 * 17, 0)), io.BytesIO())

    def test_rate(self):
        for rate in (44100, 48000):
            pcm = np.zeros((4 * rate, 2), "f")
            pcm[0, 0] = 1
            result = engine.convert(engine.convert(pcm, rate, 44100), 44100, rate)
            self.assertEqual(pcm.shape, result.shape)
            self.assertEqual(1, result[0, 0])
            self.assertFalse(result[:, 1].any())

    @unittest.skipUnless((engine.ROOT / "vocalsplit.onnx").exists(), "optional model")
    def test_silence(self):
        pcm = np.zeros((192000, 2), "f")
        np.testing.assert_array_equal(engine.request(1, 48000, pcm, ""), pcm)


if __name__ == "__main__":
    unittest.main()
