"""Exercise the editor's real request queue with deterministic fake analysis."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class EditorLineQueue(unittest.TestCase):
    def test_return_to_previous_line_during_scan(self):
        fpc = os.environ.get("USCE_FPC") or shutil.which("fpc")
        if not fpc:
            self.skipTest("Free Pascal is not installed")
        src = (ROOT / "src/media/UEditorVocal.pas").read_text(encoding="utf-8")
        types = src[src.index("  TVocalJob = record"):src.index("function EstimateStemScore")]
        queue = src[src.index("constructor TEditorVocal.Create"):src.index("function TEditorVocal.Analyze")]
        # The probe never opens audio. Exclude the preview methods from the class.
        types = "\n".join(line for line in types.splitlines()
                          if "procedure Preview(" not in line and "procedure SetPreviewVolume(" not in line)
        probe = r"""
program probe;
{$mode delphi}
uses {$IFDEF UNIX}cthreads,{$ENDIF} Classes, SysUtils, Math;
type
  IPath = IInterface;
  IAudioDecoder = IInterface;
  TAudioPlaybackStream = TObject;
  TVocalSamples = array of Single;
  TVocalWorker = class
    procedure Cancel;
    procedure LogError(const Msg, Source: string);
  end;
""" + types + r"""
var
  Log: TVocalWorker;
  Started, ContinueScan: PRTLEvent;
  Calls: integer;
procedure TVocalWorker.Cancel;
begin RTLEventSetEvent(ContinueScan); end;
procedure TVocalWorker.LogError(const Msg, Source: string);
begin Halt(5); end;
procedure TEditorVocal.Stop;
begin end;
function TEditorVocal.Analyze(const Job: TVocalJob; PitchOnly: boolean): TVocalResult;
begin
  Result := Default(TVocalResult);
  if PitchOnly then
  begin
    RTLEventSetEvent(Started);
    RTLEventWaitFor(ContinueScan);
    Result.SongSeconds := 1;
    SetLength(Result.Pitch, 100);
  end
  else
  begin
    Inc(Calls);
    SetLength(Result.Pitch, 1);
    Result.Pitch[0] := Calls;
  end;
end;
""" + queue + r"""
var
  Editor: TEditorVocal;
  Job, Audio: TVocalJob;
  Data: TVocalResult;
  Pitch: TVocalSamples;
procedure AwaitLine(Expected: integer);
var Deadline: QWord;
begin
  Deadline := GetTickCount64 + 2000;
  while not Editor.Query(Job, Data) do
  begin
    if GetTickCount64 > Deadline then Halt(1);
    Sleep(1);
  end;
  if Data.Pitch[0] <> Expected then Halt(2);
end;
begin
  Log := TVocalWorker.Create;
  Started := RTLEventCreate;
  ContinueScan := RTLEventCreate;
  Editor := TEditorVocal.Create(nil);
  try
    Job.Key := 'A';
    AwaitLine(1);
    Audio.Key := 'mix';
    Editor.SongPitch(Audio, Pitch);
    RTLEventWaitFor(Started);
    Job.Key := 'B';
    if Editor.Query(Job, Data) then Halt(3);
    Job.Key := 'A';
    if Editor.Query(Job, Data) then Halt(4);
    RTLEventSetEvent(ContinueScan);
    AwaitLine(2);
  finally
    Editor.Free;
    RTLEventDestroy(Started);
    RTLEventDestroy(ContinueScan);
    Log.Free;
  end;
end.
"""
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)
            (path / "probe.pas").write_text(probe)
            subprocess.run([fpc, "probe.pas"], cwd=path, check=True)
            subprocess.run([path / ("probe.exe" if os.name == "nt" else "probe")],
                           cwd=path, check=True, timeout=8)


if __name__ == "__main__":
    unittest.main()
