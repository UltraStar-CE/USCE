#!/usr/bin/env python3
"""Remove retired stock Lua files from the app copy staged on a DMG."""

from pathlib import Path
import re
import sys


STOCK_PLUGINS = {
    "1000blind.usdx", "2000points.usdx", "2000pointsblind.usdx",
    "5000points.usdx", "5000pointsblind.usdx", "500blind.usdx",
    "7000points.usdx", "7000pointsblind.usdx", "blindLyrics.usdx",
    "blindLyricsAndNotes.usdx", "blindNotes.usdx", "deaf.usdx", "duel.usdx",
    "guess-song.usdx", "hardcore.usdx", "holdtheline.usdx", "holdthelineblind.usdx",
    "party-audience.usdx", "party-choir.lua", "party-guess-song.lua", "party-handicap.lua",
    "party-line-effects.lua", "party-pass-mic.lua", "party-round-finish.lua",
    "party-team-scores.lua", "shortsong.usdx", "team-handicap.usdx",
    "PluginDescription.odt", "hooks.txt", "team-score-race.usdx", "teamduel.usdx",
}
# The source-built library used liblua5.x. Homebrew used liblua.5.x.
LUA_LIBRARY = re.compile(r"liblua(?:\.?5\.[1-5](?:\.\d+)?)?\.dylib")


def remove_matches(directory, matches):
    if directory.is_symlink() or not directory.is_dir():
        return
    for path in directory.iterdir():
        if matches(path.name) and (path.is_symlink() or path.is_file()):
            path.unlink()


def clean_staged_bundle(bundle):
    contents = bundle / "Contents"
    if bundle.is_symlink() or contents.is_symlink():
        return
    remove_matches(contents / "MacOS", LUA_LIBRARY.fullmatch)
    resources = contents / "Resources"
    if not resources.is_symlink():
        plugins = resources / "plugins"
        remove_matches(plugins, lambda name: name in STOCK_PLUGINS)
        if not plugins.is_symlink() and plugins.is_dir() and not any(plugins.iterdir()):
            plugins.rmdir()


if __name__ == "__main__":
    clean_staged_bundle(Path(sys.argv[1]))
