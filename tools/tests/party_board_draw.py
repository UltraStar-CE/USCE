"""Run from a configured, disposable Ubuntu checkout with Xvfb."""
import os
import shutil
from pathlib import Path
import subprocess
import tempfile

# Only instrument a private copy of the configured game.
build = tempfile.TemporaryDirectory()
root = Path(build.name) / "build"
shutil.copytree(".", root, ignore=shutil.ignore_patterns(".git", "*.o", "*.ppu", "usce", "songs"))
os.chdir(root)
main = Path("src/base/UMain.pas")
original = main.read_bytes()
source = original.decode().replace("  UParty,", "  UParty, UPartyRoundResults, UPartyConfiguredRules,")
position = source.rindex("\nprocedure Main;")
test = Path("test/TestPartyBoardDraw.inc").read_text()
entry = "Party.RegisterStockPresets;"
assert source.count(entry) == 1
with tempfile.TemporaryDirectory() as home:
    main.write_text(source[:position] + "\n" + test + source[position:].replace(entry, entry + " TestBoardDraw;"))
    # Rebuild only the instrumented game. Native dependencies are already
    # staged, and their CMake caches belong to the original source directory.
    subprocess.run(["make", "-C", "src", "../game/usce"], check=True)
    run = subprocess.run(
        ["timeout", "-k", "2", "25", "xvfb-run", "-a", "./usce", "-window", "-configfile", home + "/config.ini"],
        cwd="game", env=dict(os.environ, HOME=home, XDG_CONFIG_HOME=home, XDG_DATA_HOME=home,
                             SDL_AUDIODRIVER="dummy"), check=True, stdout=subprocess.PIPE)
    assert b"PASS: all nine tiles" in run.stdout
    print(run.stdout.decode(errors="replace"))
