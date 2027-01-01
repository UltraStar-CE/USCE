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


def pitch(wave):
    # 64 ms window every 10 ms. Use normalized autocorrelation to reject
    # aperiodic consonants, then refine the first strong peak between bins.
    mono = convert(wave, 44100, 8000).mean(axis=1)
    frames = np.lib.stride_tricks.sliding_window_view(np.pad(mono, 256), 512)[::80]
    frames = frames - frames.mean(axis=1, keepdims=True)
    spec = np.fft.rfft(frames, 1024)
    corr = np.fft.irfft(np.abs(spec) ** 2, 1024)[:, :126]
    sums = np.pad(np.cumsum(frames ** 2, axis=1), ((0, 0), (1, 0)))
    corr = 2 * corr / np.maximum(sums[:, -1:] - sums[:, :126] + sums[:, :386:-1], 1e-8)
    result = np.full(len(frames), -100, dtype="f")
    for i, c in enumerate(corr):
        if sums[i, -1] < .004:
            continue
        mid = c[8:125]
        peaks = np.flatnonzero((mid > c[7:124]) & (mid >= c[9:126]) &
                               (mid >= max(.58, .92 * mid.max())))
        if len(peaks):
            k = peaks[0] + 8
            a, b, d = c[k-1:k+2]
            lag = k + .5 * (a-d) / (a - 2*b + d)
            result[i] = 33 + 12 * np.log2(8000 / lag / 440)
    return result


@lru_cache(maxsize=1)
def aligner():
    import wordsync
    model = wordsync.Model.__new__(wordsync.Model)
    model.session = session("wordsync4.onnx")
    return model


def chart_words(parts):
    import re
    import wordsync
    # Keep chart note indices across punctuation, spacing conventions, held
    # notes and characters that expand to multiple letters (e.g. sharp s).
    chars, owners = [], []
    for index, part in enumerate(parts):
        for char in part:
            if char not in "~_":
                chars.append(char)
                owners.append(index)
    for match in re.finditer(r"\S+", "".join(chars)):
        slots = []
        for j in range(*match.span()):
            letters = wordsync.spell(chars[j])
            if letters != [wordsync.UNKNOWN]:
                slots.extend([owners[j]] * len(letters))
        if slots:
            yield match[0], slots


def align(pcm, parts, first=None):
    import wordsync
    groups = list(chart_words(parts))
    if not groups:
        return []
    heard = aligner().listen(pcm)
    line = wordsync.Line([word for word, _ in groups], time=first)
    try:
        words = wordsync.align_lines(heard, [line])[0].words
    except wordsync.DoesNotFit:
        return []
    return list(zip(words, [indices for _, indices in groups]))


def timing(wave, text):
    first, stop, *parts = text.split("\t")
    audio = wave[:int(float(stop) * 44100)]
    if not len(audio) or np.max(np.abs(audio)) < 1e-5:
        return []
    mono = convert(audio, 44100, 16000).mean(axis=1)
    marks = np.zeros((len(parts), 3), "f")
    for word, owners in align(mono, parts, float(first)):
        for i, index in enumerate(owners):
            if i and owners[i-1] == index:
                continue
            start = word.letters[i] if i else word.start
            end = next((word.letters[k] for k in range(i+1, len(owners))
                        if owners[k] != index), word.end)
            if marks[index, 1] > 0:
                start = marks[index, 0]
            marks[index] = start, end, word.score
    return marks.reshape(-1)


def rap_timing(rate, pcm, text):
    # The recognizer never sees the expected times. Only compare starts after
    # alignment, otherwise the chart itself could earn points for the singer.
    threshold, *items = text.split("\t")
    threshold = int(threshold) / 1_000_000
    times, parts = [], []
    for item in items:
        ms, part = item.split(":", 1)
        times.append(int(ms) / 1000)
        parts.append(part)
    wave = convert(pcm, rate, 44100)
    mono = wave.mean(axis=1)
    if not len(times) or np.max(np.abs(mono)) < threshold:
        return 0
    voiced = pitch(wave) > -50
    windows = np.lib.stride_tricks.sliding_window_view(
        np.pad(np.abs(mono), 1411), 2822)[::441]
    voiced &= windows.max(axis=1) >= threshold
    if not voiced.any():
        return 0
    words = align(convert(wave, 44100, 16000).mean(axis=1), parts)
    if not words:
        return 0
    total = 0
    for word, owners in words:
        # A forced alignment alone is not evidence that the lyric was sung.
        first = max(0, round(word.start * 100))
        last = round(min(word.end, word.start + .35) * 100)
        if word.score < -3 or not voiced[first:last].any():
            continue
        error = abs(word.start - times[owners[0]])
        total += np.clip((.18 - error) / .14, 0, 1)
    return round(100 * total / len(words))


def request(kind, rate, pcm, text):
    if kind == 6:
        return [rap_timing(rate, pcm, text)]
    if kind == 0:
        return pcm
    if kind == 1:
        return isolate(rate, pcm)
    if kind in (2, 3, 4, 5):
        vocal = isolate(rate, pcm) if kind in (2, 4) else pcm
        wave = convert(vocal, rate, 44100)
        contour = pitch(wave)
        if kind in (4, 5):
            return contour
        marks = []
        if text and (ROOT / "wordsync4.onnx").is_file():
            try:
                marks = timing(wave, text)
            except (ImportError, ValueError, RuntimeError, IndexError):
                # Optional timing must not disable pitch or playback.
                pass
        return np.concatenate(([len(contour), len(marks)], contour, marks, wave.reshape(-1)))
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
