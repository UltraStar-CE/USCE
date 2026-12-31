### Rap timing experiment

Run `python tools/rap_syllable_timing.py mic.wav 0.20 0.39 0.64 0.82 --tolerance-ms 45` from the repository root. Supply a short mono 16-bit PCM WAV recorded from an isolated microphone and enter expected voiced energy peaks in seconds relative to the start of the clip. Use the same song position for the recording and reference. The detector typically marks a strong frame within the vowel. Chart note starts mark the onset and can be earlier by a duration that varies from syllable to syllable, so they cannot be used directly as peak references.

Check the microphone gain first. At least one analysis frame must reach 120 RMS on the 16-bit scale (about -49 dBFS relative to full-scale amplitude). Below that, a quiet take looks like silence and all expected peaks count as missed. Nearly constant sound is also ignored when the 20th percentile of frame energy exceeds 80% of the peak. For more dynamic recordings, the noise threshold is capped at 25% of the peak so that trimmed phrases need no leading silence.

The JSON report lists the matched timestamps and their signed timing offsets, missed timestamps, and extra detections. The estimator uses energy dips to separate voiced peaks. The alignment matches as many peaks as possible in order within the tolerance, then picks the smallest total timing offset. A recording with different words can match the same expected timestamps. Background vocals, sustained speech and densely spaced syllables can also affect the report. This tool is an offline experiment and does not change game scoring.

### Other helpful tools
- UltraStar Creator https://sourceforge.net/projects/usc/ Sing-around-the-Wold-Ware
- usdx to midi converter https://github.com/eldan-dex/usdxtomidi LGPLv2.1
- UltraStar Manager https://sourceforge.net/projects/uman GPLv2
- Vocaluxe https://github.com/Vocaluxe/Vocaluxe GPLv3
- Performous https://github.com/performous/performous GPLv2+
- YASS http://www.yass-along.com/ Freeware
