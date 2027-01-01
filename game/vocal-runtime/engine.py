"""Local ONNX worker. stdin contains PCM and text, never filenames or commands."""
from pathlib import Path
import struct
import sys

import numpy as np
import onnxruntime as ort

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT))


def session(name):
    opts = ort.SessionOptions()
    opts.intra_op_num_threads = 2
    opts.add_session_config_entry("session.intra_op.allow_spinning", "0")
    return ort.InferenceSession(str(ROOT / name), opts, providers=["CPUExecutionProvider"])


def convert(pcm, source, target):
    if source == target:
        return pcm
    # Keep frame zero fixed, including after a jump to another phrase.
    samples = np.arange(round(len(pcm) * target / source)) * source / target
    return np.stack([np.interp(samples, np.arange(len(c)), c) for c in pcm.T], axis=1).astype("f")


from functools import lru_cache


@lru_cache(maxsize=1)
def splitter():
    import vocalsplit
    model = vocalsplit.Separator.__new__(vocalsplit.Separator)
    model.session = session("vocalsplit.onnx")
    return model


def isolate(rate, pcm):
    wave = convert(pcm, rate, 44100)
    if len(wave) == 176400:
        voice = splitter().separate_chunk(wave.T)
    else:
        voice = splitter().separate(wave.T)
    return convert(voice.T, 44100, rate)[:len(pcm)]


def request(kind, rate, pcm, text):
    if kind == 0:
        return pcm
    if kind == 1:
        return isolate(rate, pcm)
    raise ValueError("Unknown request")


def serve(src, dst):
    while header := src.read(16):
        kind, rate, frames, size = struct.unpack("<4I", header)
        if not (8000 <= rate <= 192000 and 0 < frames <= rate * 16 and size <= 65536):
            raise ValueError("Invalid request")
        pcm = np.frombuffer(src.read(frames * 8), "<f4").reshape(frames, 2)
        text = src.read(size).decode("utf8")
        result = np.asarray(request(kind, rate, pcm, text), dtype="<f4")
        if not np.isfinite(result).all():
            raise ValueError("Invalid inference")
        dst.write(struct.pack("<I", result.size))
        dst.write(result.tobytes())
        dst.flush()


if __name__ == "__main__":
    serve(sys.stdin.buffer, sys.stdout.buffer)
