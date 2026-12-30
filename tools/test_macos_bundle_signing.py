#!/usr/bin/env python3
"""Test macOS release staging and signing without requiring codesign."""
from pathlib import Path
import plistlib
import runpy
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


class BundleSigningTest(unittest.TestCase):
    def test_main_is_signed_through_bundle_after_nested_code(self):
        with tempfile.TemporaryDirectory() as temporary:
            bundle = Path(temporary).resolve() / 'USCE.app'
            programs = bundle / 'Contents/MacOS'
            programs.mkdir(parents=True)
            (bundle / 'Contents/Info.plist').write_bytes(
                plistlib.dumps({'CFBundleExecutable': 'usce'}))
            for name in ['usce', 'libnative.dylib']:
                (programs / name).write_bytes(bytes.fromhex('cffaedfe'))
            (programs / 'readme').write_text('not executable')
            commands = []

            def codesign(command, **kwargs):
                commands.append(command)
                return subprocess.CompletedProcess(command, 0)

            template = Path(__file__).resolve().parents[1] / 'src/macos/usce.entitlements'
            entitlements = bundle.parent / 'usce.entitlements'
            shutil.copyfile(template, entitlements)
            with patch('sys.argv', ['sign-macos-bundle.py', str(bundle), '-', str(entitlements)]), \
                    patch('subprocess.run', side_effect=codesign):
                runpy.run_path(str(Path(__file__).with_name('sign-macos-bundle.py')))
            nested = str(programs / 'libnative.dylib')
            permissions = plistlib.loads(entitlements.read_bytes())
            self.assertTrue(permissions['com.apple.security.device.audio-input'])
            self.assertTrue(permissions['com.apple.security.device.camera'])
            self.assertTrue(permissions['com.apple.security.cs.disable-library-validation'])
            self.assertEqual(commands, [
                ['codesign', '-d', nested],
                ['codesign', '--force', '--sign', '-',
                 '--preserve-metadata=entitlements', nested],
                ['codesign', '--force', '--sign', '-', '--options', 'runtime',
                 '--entitlements', str(entitlements), str(bundle)],
                ['codesign', '--verify', '--deep', '--strict', '--verbose=4', str(bundle)],
            ])

    def test_retired_lua_files_are_removed_only_from_the_staged_copy(self):
        retired = [
            'Resources/plugins/2000points.usdx', 'Resources/plugins/party-choir.lua',
            'MacOS/liblua.dylib', 'MacOS/liblua.5.4.dylib', 'MacOS/liblua5.5.dylib',
        ]
        kept = [
            'Resources/plugins/my-party.usdx', 'Resources/plugins/custom.lua',
            'Resources/songs/party-choir.lua', 'MacOS/liblua-custom.dylib', 'MacOS/usce',
        ]
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / 'USCE.app'
            staged = root / 'volume' / 'USCE.app'
            for name in retired + kept:
                path = source / 'Contents' / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(name.encode())
            shutil.copytree(source, staged)

            subprocess.run([sys.executable, Path(__file__).with_name('clean-macos-dmg.py'),
                            staged], check=True)
            for name in retired:
                self.assertFalse((staged / 'Contents' / name).exists(), name)
            for name in kept:
                self.assertEqual((staged / 'Contents' / name).read_bytes(), name.encode())
            for name in retired + kept:
                self.assertEqual((source / 'Contents' / name).read_bytes(), name.encode())

    def test_cleanup_leaves_linked_plugin_directories_alone(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            resources = root / 'USCE.app/Contents/Resources'
            resources.mkdir(parents=True)
            user_plugins = root / 'user-plugins'
            user_plugins.mkdir()
            song_mode = user_plugins / '2000points.usdx'
            song_mode.write_bytes(b'local edits')
            try:
                (resources / 'plugins').symlink_to(user_plugins, target_is_directory=True)
            except (OSError, NotImplementedError) as error:
                self.skipTest(f'Cannot create directory symlink: {error}')

            subprocess.run([sys.executable, Path(__file__).with_name('clean-macos-dmg.py'),
                            root / 'USCE.app'], check=True)
            self.assertEqual(song_mode.read_bytes(), b'local edits')


if __name__ == '__main__':
    unittest.main()
