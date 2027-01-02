"""Exercise the actual Pascal pipe client without ONNX or song files."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
PROBE = r"""
program probe;
{$mode delphi}
uses {$IFDEF UNIX}cthreads,{$ENDIF} Classes, SysUtils, UVocalWorker;
var
  Worker: TVocalWorker;
  PCM, Reply: TVocalSamples;
  Header: array[0..3] of LongWord;
  Mode: string;
  Reader, Writer: THandleStream;
  I: integer;
  Count: LongWord;
  Started: QWord;
begin
  Mode := GetEnvironmentVariable('TEST_VOCAL_PIPE');
  if ParamCount = 0 then
  begin
    Reader := THandleStream.Create(StdInputHandle);
    Writer := THandleStream.Create(StdOutputHandle);
    if Mode = 'write' then Sleep(10000);
    while true do
    begin
      Reader.ReadBuffer(Header, SizeOf(Header));
      SetLength(PCM, 2 * Header[2]);
      Reader.ReadBuffer(PCM[0], Length(PCM)*4);
      if Mode = 'read' then Sleep(10000);
      Count := Length(PCM);
      if Mode = 'oversize' then Count := High(LongWord);
      Writer.WriteBuffer(Count, 4);
      if Mode = 'partial' then Sleep(10000);
      Writer.WriteBuffer(PCM[0], Length(PCM)*4);
    end;
  end;
  if Mode = 'write' then SetLength(PCM, 8*44100)
  else SetLength(PCM, 512);
  PCM[High(PCM)] := 0.125;
  Worker := TVocalWorker.Create(600);
  try
    for I := 1 to 2 do
    begin
      Started := GetTickCount64;
      try
        Reply := Worker.Request(0, 44100, PCM);
        if (Mode <> 'echo') or (Length(Reply) <> Length(PCM)) or
          (Reply[High(Reply)] <> PCM[High(PCM)]) then Halt(1);
      except
        on E: Exception do
        begin
          if Mode = 'echo' then raise;
          if (I = 2) and (GetTickCount64 - Started >= 300) then Halt(2);
          if (I = 1) and (Mode <> 'oversize') and (GetTickCount64 - Started < 590) then Halt(3);
        end;
      end;
    end;
  finally
    Worker.Free;
  end;
end.
"""


class VocalIPC(unittest.TestCase):
    def test_deadline_and_failure_invalidation(self):
        fpc = os.environ.get("USCE_FPC") or shutil.which("fpc")
        if not fpc:
            self.skipTest("Free Pascal is not installed")
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)
            (path / "probe.pas").write_text(PROBE)
            subprocess.run([fpc, "-FU.", "-Fu" + str(ROOT / "src/media"), "probe.pas"],
                           cwd=path, check=True)
            ext = ".exe" if os.name == "nt" else ""
            probe = path / ("probe" + ext)
            (path / "vocal-runtime").mkdir()
            shutil.copy(probe, path / "vocal-runtime" / ("usce-vocals" + ext))
            for mode in ("echo", "write", "read", "partial", "oversize"):
                with self.subTest(mode=mode):
                    subprocess.run([probe, "client"], cwd=path, check=True, timeout=6,
                                   env=dict(os.environ, TEST_VOCAL_PIPE=mode))


if __name__ == "__main__":
    unittest.main()
