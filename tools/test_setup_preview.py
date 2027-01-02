"""Exercise the browser-to-setup preview handoff without opening an audio device."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


class SetupPreviewTests(unittest.TestCase):
    def test_preview_loaded_after_fade_stops_at_end_tag(self):
        fpc = os.environ.get('USCE_FPC') or shutil.which('fpc')
        if not fpc:
            self.skipTest('Free Pascal is not installed')
        source = (Path(__file__).resolve().parents[1] / 'src/screens/UScreenSong.pas').read_text(encoding='utf-8')
        start = source.index('procedure TScreenSong.CheckPreviewEnd;')
        end = source.index('\nend;', source.index('procedure TScreenSong.UpdateTransitionPreview;', start))
        harness = r'''program Probe; {$mode Delphi}{$C+}
type
  TLoad = class
    Finished, Discard: boolean;
  end;
  TAudio = class
    Position: real;
    Stops: integer;
    procedure Stop;
  end;
  TScreenSong = class
    SetupPreviewPending, HasSelection: boolean;
    Interaction: integer;
    TransitionSong: pointer;
    PreviewEnd, TransitionPreviewEnd: real;
    AudioPreviewLoad: TLoad;
    procedure CheckPreviewEnd;
    procedure UpdateTransitionPreview;
    procedure FinishPreviewLoad(var Load: TLoad; Video: boolean);
    procedure StartMusicPreview;
    procedure StopMusicPreview;
  end;
var
  Display: record CurrentScreen, NextScreen, NextScreenWithCheck: pointer; end;
  ScreenName: record Goto_SingScreen: boolean; end;
  Ini: record PreviewVolume: integer; end;
  CatSongs: record Selected: integer; end;
  AudioPlayback: TAudio;
  Browser: TScreenSong;
procedure TAudio.Stop;
begin Inc(Stops); end;
procedure TScreenSong.StopMusicPreview;
begin AudioPlayback.Stop; end;
procedure TScreenSong.StartMusicPreview;
begin AudioPreviewLoad := TLoad.Create; end;
procedure TScreenSong.FinishPreviewLoad(var Load: TLoad; Video: boolean);
begin
  Load.Free;
  Load := nil;
  AudioPlayback.Position := 9;
  PreviewEnd := 10;
end;
''' + source[start:end + 5] + r'''
begin
  AudioPlayback := TAudio.Create;
  Browser := TScreenSong.Create;
  Ini.PreviewVolume := 80;
  ScreenName.Goto_SingScreen := true;
  Display.CurrentScreen := @ScreenName;
  with Browser do
  begin
    HasSelection := true;
    SetupPreviewPending := true;
    Display.NextScreen := @ScreenName;
    UpdateTransitionPreview;
    Assert(AudioPreviewLoad = nil);
    Display.NextScreen := nil;
    UpdateTransitionPreview;
    AudioPreviewLoad.Finished := true;
    UpdateTransitionPreview;
    Assert(not SetupPreviewPending and (AudioPlayback.Stops = 0));
    AudioPlayback.Position := 10;
    UpdateTransitionPreview;
    UpdateTransitionPreview;
    Assert((AudioPlayback.Stops = 1) and (PreviewEnd = 0));
    PreviewEnd := 9;
    TransitionSong := @Browser;
    TransitionPreviewEnd := 12;
    UpdateTransitionPreview;
    Assert(AudioPlayback.Stops = 1);
    AudioPlayback.Position := 12;
    UpdateTransitionPreview;
    Assert(AudioPlayback.Stops = 2);
  end;
  Browser.Free;
  AudioPlayback.Free;
end.
'''
        with tempfile.TemporaryDirectory() as tmp:
            probe = Path(tmp) / 'probe.pas'
            probe.write_text(harness, encoding='utf-8')
            subprocess.run([fpc, '-v0', '-Ciro', str(probe)], cwd=tmp, check=True)
            subprocess.run([str(probe.with_suffix('.exe' if os.name == 'nt' else ''))], cwd=tmp, check=True)
