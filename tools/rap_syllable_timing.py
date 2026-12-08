"""Compare voiced energy peaks in a mono 16-bit mic WAV with expected syllables.

Times are seconds relative to the start of the clip. This reports timing
evidence only. It cannot tell whether the singer produced the expected words.
"""
import argparse
from array import array
import json
import math
from pathlib import Path
import statistics
import sys
import wave


def read_mono(path):
    with wave.open(str(path), "rb") as wav:
        if wav.getnchannels() != 1 or wav.getsampwidth() != 2:
            raise ValueError("Expected a mono 16-bit PCM WAV")
        frames = wav.getnframes()
        pcm = wav.readframes(frames)
        if len(pcm) != frames * 2:
            raise ValueError("WAV data is truncated")
        samples = array("h", pcm)
        if sys.byteorder != "little":
            samples.byteswap()
        return samples, wav.getframerate()


def periodicity(frame, rate):
    """Use normalized autocorrelation to reject unvoiced transients."""
    stride = max(1, round(rate / 8000))
    reduced = [
        sum(frame[i:i + stride]) / stride
        for i in range(0, len(frame) - stride + 1, stride)
    ]
    mean = sum(reduced) / len(reduced)
    centered = [sample - mean for sample in reduced]
    first = max(1, int(rate / stride / 420))
    last = min(len(centered) // 2, int(rate / stride / 70))
    best = 0.0
    for lag in range(first, last + 1):
        left, right = centered[:-lag], centered[lag:]
        level = math.sqrt(sum(x * x for x in left) * sum(y * y for y in right))
        if level:
            best = max(best, sum(x * y for x, y in zip(left, right)) / level)
    return best


def syllable_peaks(samples, rate):
    # The windows are centered at the reported times. Pad so early and late
    # syllables have the same neighborhood as any other syllable.
    frame_size = round(rate * 0.030)
    hop = round(rate * 0.010)
    padding = frame_size // 2
    padded = [0] * padding + list(samples) + [0] * frame_size
    positions = range(0, len(samples), hop)
    energy = [
        math.sqrt(sum(x * x for x in padded[i:i + frame_size]) / frame_size)
        for i in positions
    ]
    if not energy or not max(energy):
        return []
    noise = sorted(energy)[len(energy) // 5]
    floor = max(120, 2.5 * noise, 0.12 * max(energy))
    smooth = [
        statistics.median(energy[max(0, i - 1):i + 2])
        for i in range(len(energy))
    ]
    peaks = []
    for i, level in enumerate(smooth):
        if level < floor:
            continue
        before = smooth[max(0, i - 5):i] or [0]
        after = smooth[i + 1:i + 6] or [0]
        if level < max(before[-2:] + after[:2]):
            continue
        if min(before) > level * 0.74 or min(after) > level * 0.74:
            continue
        offset = i * hop
        if periodicity(padded[offset:offset + frame_size], rate) < 0.60:
            continue
        time = offset / rate
        if peaks and time - peaks[-1][0] < 0.065:
            if level > peaks[-1][1]:
                peaks[-1] = time, level
        else:
            peaks.append((time, level))
    return [time for time, _ in peaks]


def compare(expected, detected, tolerance):
    """Match sorted events in order, pairing the earliest events within tolerance."""
    matches, missed, extras = [], [], []
    i = j = 0
    while i < len(expected) and j < len(detected):
        delta = detected[j] - expected[i]
        if delta < -tolerance:
            extras.append(detected[j])
            j += 1
        elif delta > tolerance:
            missed.append(expected[i])
            i += 1
        else:
            matches.append({
                "expected_s": round(expected[i], 4),
                "detected_s": round(detected[j], 4),
                "offset_ms": round(delta * 1000, 1),
            })
            i += 1
            j += 1
    return {
        "matches": matches,
        "missed_s": missed + expected[i:],
        "extra_s": [round(time, 4) for time in extras + detected[j:]],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("wav", type=Path, help="Path to a mono 16-bit PCM WAV clip")
    parser.add_argument("expected", type=float, nargs="+", help="Expected syllable times in seconds")
    parser.add_argument("--tolerance-ms", type=float, default=65, help="Matching window in ms (default: 65)")
    args = parser.parse_args()
    if not math.isfinite(args.tolerance_ms) or args.tolerance_ms <= 0:
        parser.error("Tolerance must be finite and positive")
    try:
        samples, rate = read_mono(args.wav)
    except (OSError, EOFError, ValueError, wave.Error) as error:
        parser.error(str(error) or "Invalid WAV file")
    if rate < 8000 or not samples:
        parser.error("Expected nonempty audio at 8 kHz or above")
    if any(not math.isfinite(t) or not 0 <= t < len(samples) / rate for t in args.expected):
        parser.error("Expected syllable times must be inside the clip")
    peaks = syllable_peaks(samples, rate)
    print(json.dumps(compare(sorted(args.expected), peaks, args.tolerance_ms / 1000), indent=2))


if __name__ == "__main__":
    main()
