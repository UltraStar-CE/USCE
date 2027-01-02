"""Verify the vocal install rules in a disposable prefix without an SDK."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class VocalInstall(unittest.TestCase):
    @unittest.skipUnless(shutil.which("make") and shutil.which("install"), "Requires POSIX make tools")
    def test_model_ownership(self):
        source = (ROOT / "Makefile.in").read_text()
        rules = source[source.index(".PHONY: install-exec"):source.index("# FPC target platform")]
        rules += source[source.index(".PHONY: uninstall-exec"):source.index(
            "#####", source.index(".PHONY: uninstall-exec"))]
        for enabled in ("yes", "no"):
            with self.subTest(worker=enabled), tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                files = root / "game/vocal-runtime"
                files.mkdir(parents=True)
                (root / "game/usce").touch()
                (files / "usce-vocals").touch()
                (root / "Makefile").write_text(rules.replace("@BUILD_VOCAL_WORKER@", enabled))
                make = ["make", "-s", "USCE_GAME_DIR=game", "USCE_BIN=game/usce",
                        "USCE_BIN_NAME=usce", "bindir=out", "MKDIR=mkdir -p",
                        "INSTALL_DATA=install -m 644", "INSTALL_PROGRAM=install"]
                subprocess.run(make + ["install-exec"], cwd=root, check=True)
                installed = root / "out/vocal-runtime"
                self.assertEqual(installed.exists(), enabled == "yes")
                if enabled == "no":
                    continue
                user_file = installed / "vocalsplit.onnx"
                user_file.write_bytes(b"added later")
                subprocess.run(make + ["uninstall-exec"], cwd=root, check=True)
                self.assertEqual(user_file.read_bytes(), b"added later")
                (files / "wordsync4.onnx").write_bytes(b"packaged")
                subprocess.run(make + ["install-exec"], cwd=root, check=True)
                packaged = installed / "wordsync4.onnx"
                self.assertEqual(packaged.read_bytes(), b"packaged")
                subprocess.run(make + ["uninstall-exec"], cwd=root, check=True)
                self.assertFalse(packaged.exists())
                self.assertEqual(user_file.read_bytes(), b"added later")


if __name__ == "__main__":
    unittest.main()
