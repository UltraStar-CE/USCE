### Rap timing experiment

Run `python tools/rap_syllable_timing.py mic.wav 0.20 0.39 0.64 0.82 --tolerance-ms 45` from the repository root. Supply a short mono 16-bit PCM WAV recorded from an isolated microphone and enter the expected syllable times in seconds relative to the start of the clip. Align the recording and expected times to the same song position before running the comparison.

The JSON report lists the matched timestamps and their signed timing offsets, missed timestamps, and extra detections. The estimator looks for voiced energy peaks separated by energy dips. A recording with different words can match the same expected timestamps. Background vocals, sustained speech and densely spaced syllables can also affect the report. This tool is an offline experiment and does not change game scoring.

### Other helpful tools
- UltraStar Creator https://sourceforge.net/projects/usc/ Sing-around-the-Wold-Ware
- usdx to midi converter https://github.com/eldan-dex/usdxtomidi LGPLv2.1
- UltraStar Manager https://sourceforge.net/projects/uman GPLv2
- Vocaluxe https://github.com/Vocaluxe/Vocaluxe GPLv3
- Performous https://github.com/performous/performous GPLv2+
- YASS http://www.yass-along.com/ Freeware
