"""Package a native /usr-prefix build; no user data or maintainer scripts."""
import argparse
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]

def build(version, output, themes, projectm_prefix, opencv_prefix):
    arch = subprocess.check_output(['dpkg', '--print-architecture'], text=True).strip()
    if arch != 'arm64' and not str(projectm_prefix).strip():
        raise ValueError('Set USCE_PROJECTM_PREFIX for make deb, or pass --projectm-prefix to this script')
    if not str(opencv_prefix).strip():
        raise ValueError('Set USCE_OPENCV_PREFIX for make deb, or pass --opencv-prefix to this script')
    opencv_prefix = Path(opencv_prefix).resolve()
    opencv_notices = {
        'LICENSE': opencv_prefix / 'share/doc/opencv/LICENSE',
        'SoftFloat-COPYING.txt': opencv_prefix / 'share/licenses/opencv4/SoftFloat-COPYING.txt',
    }
    for source in opencv_notices.values():
        if not source.is_file():
            raise ValueError(f'Missing private OpenCV license notice: {source}. '
                             'Follow the OpenCV build and license staging steps in .github/workflows/platform-builds.yml')
    version = version.replace('-dev.', '~dev.')
    if not re.fullmatch(r'[0-9]{4}\.(?:[1-9]|1[0-2])\.[0-9]+(?:[~+][a-zA-Z0-9.+~]+)?', version):
        raise ValueError('Invalid Debian package version')
    output = Path(output).resolve()
    output.mkdir(parents=True, exist_ok=True)
    themes = Path(themes).resolve()
    if not (themes / 'Modern.ini').is_file():
        raise ValueError('Missing reviewed theme bundle')
    with tempfile.TemporaryDirectory(prefix='usce-deb-') as temp:
        work = Path(temp)
        stage = work / 'stage'
        subprocess.run(['make', 'DESTDIR=' + str(stage), 'USCE_THEMES_DIR=' + str(themes), 'install'], cwd=ROOT, check=True)
        executable = stage / 'usr/bin/usce'
        if not executable.is_file():
            raise ValueError('Configure with --prefix=/usr before building the package')
        copyright_path = stage / 'usr/share/doc/usce/copyright'
        copyright_path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / 'LICENSE', copyright_path)
        needed = subprocess.check_output(['patchelf', '--print-needed', str(executable)], text=True).splitlines()
        private_dir = stage / 'usr/lib/usce'
        private_dir.mkdir(parents=True)
        private_libs = []
        shlibs = []
        with copyright_path.open('a', encoding='utf-8') as copyright_file:
            if arch == 'arm64':
                if any(name.startswith('libprojectM-4.so.') for name in needed):
                    raise ValueError('Build the ARM64 package without desktop projectM for OpenGL ES')
            else:
                prefix = Path(projectm_prefix).resolve()
                library = prefix / 'lib/libprojectM-4.so'
                if not library.is_file():
                    raise ValueError(f'Missing projectM 4 shared library: {library}')
                soname = subprocess.check_output(['patchelf', '--print-soname', str(library)], text=True).strip()
                match = re.fullmatch(r'(libprojectM-4)\.so\.(\d+)', soname)
                if not match or soname not in needed:
                    raise ValueError('Build USCE against the private projectM 4 library: ' + soname)
                target = private_dir / soname
                shutil.copyfile(library, target)
                private_libs.append(target)
                shlibs.append(f'{match[1]} {match[2]} usce')
                notices = {name: prefix / 'share/doc/projectm' / name for name in (
                    'copyright', 'copying', 'milkdrop-fft-license', 'hlslparser-license',
                    'projectm-eval-license', 'soil2-etc1-notice')}
                notices.update({
                    'glm-license': ROOT / 'dists/linux/projectm-glm-license.txt',
                    'soil2-etc1-license': Path('/usr/share/common-licenses/Apache-2.0'),
                })
                for name, source in notices.items():
                    copyright_file.write(f'\n\n--- projectM {name} ---\n\n')
                    copyright_file.write(source.read_text(encoding='utf-8').rstrip() + '\n')
            for name, source in opencv_notices.items():
                copyright_file.write(f'\n\n--- OpenCV {name} ---\n\n')
                copyright_file.write(source.read_text(encoding='utf-8').rstrip() + '\n')

        for module in ('core', 'imgproc', 'imgcodecs', 'videoio'):
            source = opencv_prefix / 'lib' / f'libopencv_{module}.so'
            if not source.is_file():
                raise ValueError(f'Missing private OpenCV library: {source}')
            opencv_soname = subprocess.check_output(['patchelf', '--print-soname', str(source)], text=True).strip()
            soname_match = re.fullmatch(rf'(libopencv_{module})\.so\.(\d+)', opencv_soname)
            if not soname_match:
                raise ValueError('Unexpected OpenCV SONAME: ' + opencv_soname)
            if module == 'videoio' and opencv_soname not in needed:
                raise ValueError('Build USCE against the private OpenCV prefix')
            target = private_dir / opencv_soname
            shutil.copyfile(source, target)
            # RUNPATH on the executable does not apply to dependencies of these libraries.
            subprocess.run(['patchelf', '--set-rpath', '$ORIGIN', str(target)], check=True)
            private_libs.append(target)
            shlibs.append(f'{soname_match[1]} {soname_match[2]} usce')
        (work / 'debian').mkdir()
        (work / 'debian/shlibs.local').write_text('\n'.join(shlibs) + '\n')
        (work / 'debian/control').write_text('Source: usce\nSection: games\nPriority: optional\nMaintainer: UltraStar Community Edition contributors <noreply@github.com>\n\nPackage: usce\nArchitecture: any\nDescription: UltraStar Community Edition karaoke game\n')
        receiver = stage / 'usr/bin/libusce-phone-audio.so'
        if not receiver.is_file():
            raise ValueError('Build and stage the native phone receiver before packaging')
        result = subprocess.check_output(['dpkg-shlibdeps', '-O', '-S' + str(stage),
                                          '-l' + str(private_dir), '-xusce',
                                          '-e' + str(executable), '-e' + str(receiver),
                                          *['-e' + str(library) for library in private_libs]], cwd=work, text=True)
        subprocess.run(['patchelf', '--set-rpath', '$ORIGIN/../lib/usce', str(executable)], check=True)
        dependencies = result.strip().removeprefix('shlibs:Depends=')
        # These are loaded dynamically and therefore absent from ELF NEEDED.
        linked = {part.strip().split()[0] for part in dependencies.split(',')}
        dynamic = ['libgl1', 'libsqlite3-0', 'libportaudio2', 'fonts-dejavu-core']
        if arch == 'arm64':
            dynamic.extend(['libegl1', 'libgles2'])
        dependencies += ''.join(', ' + package for package in dynamic if package not in linked)
        control = stage / 'DEBIAN'
        control.mkdir()
        size = sum(p.stat().st_size for p in stage.rglob('*') if p.is_file()) // 1024
        (control / 'control').write_text(f'Package: usce\nVersion: {version}\nArchitecture: {arch}\nSection: games\nPriority: optional\nMaintainer: UltraStar Community Edition contributors <noreply@github.com>\nDepends: {dependencies}\nInstalled-Size: {size}\nHomepage: https://github.com/UltraStar-CE/USCE\nDescription: UltraStar Community Edition karaoke game\n Sing along with music videos and score your pitch.\n')
        suffix = '' if arch == 'amd64' else '-' + arch
        target = output / f'USCE-linux-deb{suffix}-{version}.deb'
        subprocess.run(['dpkg-deb', '--root-owner-group', '--build', str(stage), str(target)], check=True)
        return target

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--version', required=True)
    parser.add_argument('--output', required=True)
    parser.add_argument('--themes', required=True)
    parser.add_argument('--projectm-prefix', default='', help='Private projectM 4 installation prefix for x86 packages')
    parser.add_argument('--opencv-prefix', required=True, help='Installation prefix for the private OpenCV libraries and license notices')
    args = parser.parse_args()
    try:
        print(build(args.version, args.output, args.themes, args.projectm_prefix, args.opencv_prefix))
    except ValueError as error:
        parser.error(str(error))
