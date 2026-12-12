"""Collect and checksum exact-version release artifacts."""
import hashlib, re, shutil, sys, zipfile
from pathlib import Path

def package(source, dest, version):
    if not re.fullmatch(r'[0-9]{4}\.(?:[1-9]|1[0-2])\.[0-9]+', version):
        raise ValueError('Invalid release version')
    source, dest = Path(source), Path(dest)
    if dest.exists() and list(dest.iterdir()):
        raise ValueError('Release output directory must be empty')
    dest.mkdir(parents=True, exist_ok=True)
    names = {'USCE-windows-installer-' + version: '.exe', 'USCE-windows-portable-' + version: '.zip',
             'USCE-linux-' + version: '.AppImage', 'USCE-linux-aarch64-' + version: '.AppImage',
             'USCE-linux-deb-' + version: '.deb', 'USCE-linux-deb-arm64-' + version: '.deb',
             'USCE-linux-binary-amd64-' + version: '.tar.gz', 'USCE-linux-binary-arm64-' + version: '.tar.gz',
             'USCE-linux-flatpak-x86_64-' + version: '.flatpak', 'USCE-linux-flatpak-aarch64-' + version: '.flatpak',
             'USCE-mac-ARM-' + version: '.dmg', 'USCE-mac-x86-' + version: '.dmg'}
    if set(p.name for p in source.iterdir()) != set(names):
        raise ValueError(f'Expected exactly {len(names)} matching platform artifacts')
    for name, ext in names.items():
        directory = source / name
        files = sorted(p for p in directory.rglob('*') if p.is_file())
        if not files or any(p.is_symlink() for p in directory.rglob('*')):
            raise ValueError('Missing or unsupported artifact contents')
        input_name = name + ext
        # Keep the version in the build artifact while giving each published Flatpak a fixed URL.
        output_name = name.removesuffix('-' + version) + ext if ext == '.flatpak' else input_name
        target = dest / output_name
        if ext == '.zip':
            if not (directory / 'usce.exe').is_file():
                raise ValueError('Portable artifact is missing the game executable')
            with zipfile.ZipFile(str(target), 'w', zipfile.ZIP_DEFLATED) as archive:
                for p in files:
                    # Artifact extraction times change on retries. Keep ZIP bytes stable.
                    entry = zipfile.ZipInfo(p.relative_to(directory).as_posix(), (1980, 1, 1, 0, 0, 0))
                    entry.compress_type = zipfile.ZIP_DEFLATED
                    entry.external_attr = 0o100644 << 16
                    archive.writestr(entry, p.read_bytes())
        else:
            if len(files) != 1 or files[0].name != input_name:
                raise ValueError('Platform artifact name does not match the release')
            shutil.copyfile(files[0], target)
    (dest / 'VERSION').write_text(version + '\n')
    manifest = [{'name': p.name, 'sha256': hashlib.sha256(p.read_bytes()).hexdigest()} for p in sorted(dest.iterdir())]
    (dest / 'SHA256SUMS').write_text(''.join('{}  {}\n'.format(p['sha256'], p['name']) for p in manifest))
    return manifest

if __name__ == '__main__':
    package(sys.argv[1], sys.argv[2], sys.argv[3])
