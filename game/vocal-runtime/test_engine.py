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

    def test_pitch(self):
        for hz, tone in ((220, 21), (440, 33)):
            x = np.arange(44100) / 44100
            sound = np.sin(2 * np.pi * hz * x).astype("f")
            contour = engine.pitch(np.column_stack([sound, sound]))
            self.assertAlmostEqual(float(np.median(contour)), tone, delta=.15)
        self.assertTrue((engine.pitch(np.zeros((44100, 2), "f")) < -50).all())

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
