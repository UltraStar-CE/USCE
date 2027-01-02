"""Exercise the singing cue logic without speech, audio or a graphics driver."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


def section(source, start, end):
    offset = source.index(start)
    return source[offset:source.index(end, offset)]


class AccessibilityCueTests(unittest.TestCase):
    def test_phrase_boundaries_concealment_and_pitches(self):
        fpc = os.environ.get('USCE_FPC') or shutil.which('fpc')
        if not fpc:
            self.skipTest('Free Pascal is not installed')
        speech = (ROOT / 'src/base/UAccessibility.pas').read_text(encoding='utf-8')
        notes = (ROOT / 'src/base/UNote.pas').read_text(encoding='utf-8')
        offset = section(notes, 'RelativeMidiPitchOffset =', ';')
        notes = notes.split('implementation', 1)[1]
        sing = (ROOT / 'src/screens/controllers/UScreenSingController.pas').read_text(encoding='utf-8')
        program = '''
program Probe;
{$mode delphi}
uses SysUtils, Math;
const ''' + offset + ''';
type
  TNote = record
    NoteType: (ntNormal, ntGolden);
    StartBeat, Duration, Tone: integer;
    Text: UTF8String;
  end;
  TLine = record
    StartBeat, EndBeat: integer;
    Notes: array[0..0] of TNote;
  end;
  TSong = class
    Tracks: array[0..0] of record
      CurrentLine, PitchLabelOffset: integer;
      Lines: array[0..1] of TLine;
    end;
  end;
  TScreenSingController = class
    Paused, ShowsLyrics: boolean;
    FHiddenLyricLines: array[0..1] of boolean;
    function ShowsRemoteLyrics: boolean;
    function AllowsLyricCue(TrackIndex, LineIndex: integer): boolean;
  end;
var
  CurrentSong, SingLastSong: TSong;
  ScreenSing: TScreenSingController;
  Party: record bPartyGame: boolean; end;
  LyricsState: record CurrentBeat: integer; end;
  SingLineMode: (lmAfter, lmEarly, lmOff);
  SingGuideOn: boolean;
  PendingRatings, LastCue: UTF8String;
  SingAnnouncedLine: array[0..0] of integer;
  SingLastBeat, Pitch, Cues: integer;
procedure AccSpeak(const S: UTF8String; Interrupt: boolean);
begin Inc(Cues); LastCue := S; end;
procedure GuideOn(Value: integer); begin Pitch := Value; end;
procedure GuideOff; begin Pitch := -1; end;
procedure GuideClose; begin GuideOff; end;
function GuideTrack: integer; begin Result := 0; end;
function MultipleSungTracks: boolean; begin Result := false; end;
function TrackSingers(Track: integer): UTF8String; begin Result := ''; end;
'''
        program += section(notes, 'function ChartMidiPitchOffset(', 'function TrackMidiPitchOffset(')
        program += section(notes, 'function ChartMidiPitch(', 'function ScoringBeatAtOrAfter(')
        program += section(sing, 'function TScreenSingController.ShowsRemoteLyrics',
                           'procedure TScreenSingController.SendRemoteLyrics;')
        program += section(speech, 'function SingTrackValid(', 'function MultipleSungTracks:')
        program += section(speech, 'function LineText(', 'function SingerName(')
        program += section(speech, 'function SpokenLine(', 'procedure AccLineRating(')
        program += section(speech, 'procedure SingUpdate(', 'procedure AccKaraokeToggled;')
        program += '''
procedure Frame(Beat, Line: integer);
begin
  LyricsState.CurrentBeat := Beat;
  CurrentSong.Tracks[0].CurrentLine := Line;
  SingUpdate(true);
end;
begin
  ScreenSing := TScreenSingController.Create;
  ScreenSing.ShowsLyrics := true;
  CurrentSong := TSong.Create;
  with CurrentSong.Tracks[0] do
  begin
    Lines[0].Notes[0].Text := 'first';
    Lines[0].Notes[0].Duration := 8;
    Lines[0].Notes[0].Tone := 68;
    Lines[1].Notes[0].Text := 'second';
    Lines[1].Notes[0].StartBeat := 8;
    Lines[1].Notes[0].Duration := 8;
    Lines[1].Notes[0].Tone := 72;
    PitchLabelOffset := ChartMidiPitchOffset(68, 72) - RelativeMidiPitchOffset;
  end;
  SingGuideOn := true;
  Frame(-1, 0); Frame(7, 0);
  if (Cues <> 1) or (LastCue <> 'first') or (Pitch <> 68) then Halt(1);
  Frame(8, 1); Frame(9, 1);
  if (Cues <> 2) or (LastCue <> 'second') or (Pitch <> 72) then Halt(2);
  SingUpdate(false);
  Frame(6, 0); Frame(10, 1);
  if (Cues <> 4) or (LastCue <> 'second') then Halt(3);
  SingUpdate(false);
  Frame(6, 0); Frame(8, 0); Frame(9, 1);
  if Cues <> 6 then Halt(4);
  SingUpdate(false);
  Party.bPartyGame := true;
  ScreenSing.FHiddenLyricLines[1] := true;
  SingLineMode := lmEarly;
  Frame(1, 0);
  if (Cues <> 6) or (SpokenLine(0, 1) <> '') then Halt(5);
  if not ScreenSing.AllowsLyricCue(1, 1) then Halt(6);
  ScreenSing.ShowsLyrics := false;
  if SpokenLine(0, 0) <> '' then Halt(7);
  Party.bPartyGame := false;
  if SpokenLine(0, 1) <> 'second' then Halt(8);
  with CurrentSong.Tracks[0] do
  begin
    Lines[0].Notes[0].Tone := 8;
    PitchLabelOffset := ChartMidiPitchOffset(8, 12) - RelativeMidiPitchOffset;
  end;
  Frame(2, 0);
  if Pitch <> 68 then Halt(9);
  ScreenSing.Free;
  CurrentSong.Free;
end.
'''
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)
            (path / 'probe.pas').write_text(program, encoding='utf-8')
            subprocess.run([fpc, '-Ciro', 'probe.pas'], cwd=path, check=True)
            subprocess.run([path / ('probe.exe' if os.name == 'nt' else 'probe')], check=True)
