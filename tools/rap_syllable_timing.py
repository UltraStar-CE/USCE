"""Compare voiced energy peaks in a mono 16-bit mic WAV with expected peaks.

Times are seconds relative to the start of the clip. A detection marks the
strongest voiced energy frame within the syllable, typically in the vowel.
This reports timing evidence only and cannot identify the words sung.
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
    maximum = max(energy, default=0)
    if maximum < 120:
        return []
    noise = sorted(energy)[len(energy) // 5]
    # Reject nearly constant sound, but allow a trimmed phrase whose
    # quietest fifth still contains voice rather than room noise.
    if noise > 0.8 * maximum:
        return []
    floor = max(120, min(2.5 * noise, 0.25 * maximum), 0.12 * maximum)
    smooth = [
        statistics.median(energy[max(0, i - 1):i + 2])
        for i in range(len(energy))
    ]
    peaks = []
    valley = math.inf
    plateau_start = 0
    for i, level in enumerate(smooth):
        valley = min(valley, level)
        if i and level != smooth[i - 1]:
            plateau_start = i
        before = smooth[plateau_start - 1] if plateau_start else 0
        after = smooth[i + 1] if i + 1 < len(smooth) else 0
        if level < floor or level <= max(before, after):
            continue
        offset = ((plateau_start + i) // 2) * hop
        if periodicity(padded[offset:offset + frame_size], rate) < 0.60:
            continue
        time = offset / rate
        # A long vowel can have ripple across its plateau. Keep its strongest
        # peak unless the valley is deep enough relative to both peaks.
        merged = peaks and (time - peaks[-1][0] < 0.065 or valley > 0.74 * min(level, peaks[-1][1]))
        if merged and level <= peaks[-1][1]:
            continue
        if merged and peaks[-1][1] >= 0.95 * level:
            # Small gain drift across a sustained vowel keeps its first anchor.
            peaks[-1] = peaks[-1][0], level
        else:
            # A stronger vowel can supersede a quieter voiced consonant.
            if merged:
                peaks.pop()
            start = (plateau_start + i) // 2
            while start and smooth[start - 1] >= 0.95 * level:
                start -= 1
            peaks.append((start * hop / rate, level))
        valley = level
    return [time for time, _ in peaks]


def compare(expected, detected, tolerance):
    """Maximize in-order matches, then minimize their total absolute offset."""
    # Store one byte per decision to reconstruct the alignment. Only the score
    # rows for the current and next expected event are needed at any step.
    skip_expected, skip_detection, match = 0, 1, 2
    decisions = [bytearray(len(detected)) for _ in expected]
    next_scores = [(0, 0.0)] * (len(detected) + 1)
    for i in range(len(expected) - 1, -1, -1):
        scores = [(0, 0.0)] * (len(detected) + 1)
        for j in range(len(detected) - 1, -1, -1):
            best, decision = next_scores[j], skip_expected
            if scores[j + 1] >= best:
                best, decision = scores[j + 1], skip_detection
            distance = abs(detected[j] - expected[i])
            if distance <= tolerance or math.isclose(distance, tolerance, rel_tol=1e-12):
                count, offset = next_scores[j + 1]
                candidate = (count + 1, offset - distance)
                if candidate >= best:
                    best, decision = candidate, match
            scores[j] = best
            decisions[i][j] = decision
        next_scores = scores

    matches, missed, extras = [], [], []
    i = j = 0
    while i < len(expected) and j < len(detected):
        decision = decisions[i][j]
        if decision == skip_detection:
            extras.append(detected[j])
            j += 1
        elif decision == skip_expected:
            missed.append(expected[i])
            i += 1
        else:
            matches.append({
                "expected_s": round(expected[i], 4),
                "detected_s": round(detected[j], 4),
                "offset_ms": round((detected[j] - expected[i]) * 1000, 1),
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
    parser.add_argument("expected", type=float, nargs="+", help="Expected voiced energy peaks in seconds")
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
        parser.error("Expected peak times must be inside the clip")
    peaks = syllable_peaks(samples, rate)
    print(json.dumps(compare(sorted(args.expected), peaks, args.tolerance_ms / 1000), indent=2))


if __name__ == "__main__":
    main()
