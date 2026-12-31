"""Exercise the actual macOS download command without network access or Homebrew."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


@unittest.skipIf(os.name == "nt", "requires POSIX bash")
class MacCompilerDownload(unittest.TestCase):
    def test_isolated_download_and_failure_cleanup(self):
        script = Path(__file__).resolve().parents[1] / "dists/macos/make_fpc.sh"
        with tempfile.TemporaryDirectory() as root:
            home = Path(root)
            for name in ("runner temp", "system temp"):
                (home / name).mkdir()
            for runner, system in [(True, False), (True, True), (False, True), (False, False)]:
                with self.subTest(runner=runner, system=system):
                    env = {"HOME": root, "PATH": os.environ["PATH"]}
                    if system:
                        env["TMPDIR"] = str(home / "system temp")
                    if runner:
                        env["RUNNER_TEMP"] = str(home / "runner temp")
                    # Stop at curl. A failed transfer must also clean the partial archive.
                    result = subprocess.run(["bash", "-c", r"""
curl() {
    while [[ $# -gt 0 && $1 != -o ]]; do shift; done
    [[ $# == 3 && $3 == https://gitlab.com/* ]] || return 1
    printf '%s\n' "$2"
    touch "$2" || return 1
    return 42
}
source "$1"
""", "test", str(script)], env=env, capture_output=True, text=True)
                    self.assertEqual(result.returncode, 42, result.stderr)
                    archive = Path(result.stdout.strip())
                    expected = env.get("RUNNER_TEMP", env.get("TMPDIR", "/tmp"))
                    self.assertEqual(archive.parent.parent, Path(expected))
                    self.assertTrue(archive.parent.name.startswith("usce-fpc."))
                    self.assertFalse(archive.parent.exists())
