#!/usr/bin/env python3
"""Builds the release for Linux, and packs it as a .deb and as a .tar.gz for x64.

Run it in `app` on Ubuntu 22.04, the oldest that is supported, or the package won't start on it:

    python3 tool/package_linux.py

It needs what `flutter build linux` needs, `dpkg-dev` and `binutils`. Both files end up in `build/linux`.
"""

import argparse
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

APP = Path(__file__).resolve().parent.parent
BUNDLE = APP / 'build/linux/x64/release/bundle'
OUT = APP / 'build/linux'
PACKAGE = APP / 'linux/package'
ID = 'com.roman10.pursefolk'

# Of Ubuntu 22.04. Raise it when that isn't supported any more.
NEWEST_GLIBC = (2, 35)

# Only Android uses `jni`, but Flutter builds it along. It would ask for a whole Java.
NOT_NEEDED = ['libdartjni.so']

# Loaded only once the app runs, so nothing in the programs tells. Without them it stops at once.
LOADED_LATER = 'libegl1, libgl1, libgles2'

# What can be started. The second is for AI apps, see `packages/agents`.
STARTED = ['pursefolk', 'pursefolk-mcp']

CONTROL = """\
Package: pursefolk
Version: {version}
Architecture: amd64
Maintainer: {maintainer}
Installed-Size: {size}
Depends: {depends}
Recommends: avahi-daemon, gnome-keyring | org.freedesktop.secrets
Section: misc
Priority: optional
Homepage: https://github.com/roman10/financially
Description: Your finances, on your own devices
 Pursefolk reads the files that your banks give you, and shows what you have,
 where it went and what needs you. Everything stays on your own devices, and is
 encrypted there.
"""

COPYRIGHT = """\
Copyright 2026 roman10 and the Pursefolk contributors
Source: https://github.com/roman10/financially

Pursefolk is free software: you can redistribute it and change it under the
terms of version 3 of the GNU Affero General Public License, with an exception
for app stores. It comes without any warranty. The licence and the exception
are in the app too, under Licences.

The licences of what it is built with are in
/usr/lib/pursefolk/data/flutter_assets/NOTICES.Z, which gzip can read.
"""


def run(*command):
    return subprocess.run(command, check=True, text=True, stdout=subprocess.PIPE).stdout


def programs(folder):
    return [*(folder / name for name in STARTED), *sorted((folder / 'lib').glob('*.so'))]


def newest_glibc(files):
    """The version of the C library that they need, and the file that needs it."""
    return max(
        ((int(major), int(minor)), file.name)
        for file in files
        for major, minor in re.findall(r'\bGLIBC_(\d+)\.(\d+)', run('objdump', '-T', str(file)))
    )


def depends(files, folder):
    """The packages that they need, as this system calls them."""
    (folder / 'debian').mkdir()
    (folder / 'debian/control').write_text(
        'Source: pursefolk\n\nPackage: pursefolk\nArchitecture: amd64\n'
    )
    own = f'-l{files[0].parent}/lib'
    command = ['dpkg-shlibdeps', '-O', '--ignore-missing-info', own, *map(str, files)]
    done = subprocess.run(command, cwd=folder, text=True, capture_output=True)
    # It has much to say about libraries that are only for the app, and none of it matters.
    if done.returncode != 0:
        sys.exit(done.stderr)
    return done.stdout.strip().removeprefix('shlibs:Depends=')


def pack_tar(bundle, version):
    folder = f'pursefolk-{version}'
    target = OUT / f'{folder}-linux-x64.tar.gz'

    def nobody(info):
        info.uid = info.gid = 0
        info.uname = info.gname = 'root'
        return info

    with tarfile.open(target, 'w:gz') as tar:
        tar.add(bundle, folder, filter=nobody)
        for file in sorted(PACKAGE.iterdir()):
            tar.add(file, f'{folder}/{file.name}', filter=nobody)
    return target


def pack_deb(bundle, version, maintainer, folder):
    root = folder / 'root'
    shutil.copytree(bundle, root / 'usr/lib/pursefolk')
    (root / 'usr/bin').mkdir()
    for name in STARTED:
        (root / 'usr/bin' / name).symlink_to(f'../lib/pursefolk/{name}')
    applications = root / 'usr/share/applications'
    applications.mkdir(parents=True)
    shutil.copy(PACKAGE / f'{ID}.desktop', applications)
    for icon in (bundle / 'data/icons').glob('*.png'):
        place = root / f'usr/share/icons/hicolor/{icon.stem}x{icon.stem}/apps'
        place.mkdir(parents=True)
        shutil.copy(icon, place / f'{ID}.png')
    doc = root / 'usr/share/doc/pursefolk'
    doc.mkdir(parents=True)
    (doc / 'copyright').write_text(COPYRIGHT)

    size = sum(file.lstat().st_size for file in root.rglob('*') if file.is_file())
    (root / 'DEBIAN').mkdir()
    (root / 'DEBIAN/control').write_text(
        CONTROL.format(
            version=version,
            maintainer=maintainer,
            size=size // 1024,
            depends=f'{depends(programs(bundle), folder)}, {LOADED_LATER}',
        )
    )
    # Whatever the person who builds it lets others read.
    for path in root.rglob('*'):
        if not path.is_symlink():
            path.chmod(0o755 if path.is_dir() or path.name in STARTED else 0o644)
    root.chmod(0o755)
    target = OUT / f'pursefolk_{version}_amd64.deb'
    run('dpkg-deb', '--root-owner-group', '-Zxz', '--build', str(root), str(target))
    return target


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('--maintainer', default='Pursefolk', help='as in “Name <address>”')
    parser.add_argument('--no-build', action='store_true', help='pack the release that is there')
    parser.add_argument('--any-system', action='store_true', help='also if older ones can’t start it')
    options = parser.parse_args()

    if not options.no_build:
        subprocess.run(['flutter', 'build', 'linux', '--release'], cwd=APP, check=True)
    version = re.search(r'^version: ([\d.]+)', (APP / 'pubspec.yaml').read_text(), re.M)[1]

    with tempfile.TemporaryDirectory() as temporary:
        folder = Path(temporary)
        bundle = folder / 'bundle'
        shutil.copytree(BUNDLE, bundle, ignore=shutil.ignore_patterns(*NOT_NEEDED))
        glibc, file = newest_glibc(programs(bundle))
        if glibc > NEWEST_GLIBC and not options.any_system:
            sys.exit(
                f'{file} needs glibc {glibc[0]}.{glibc[1]}, so it wouldn’t start on Ubuntu 22.04. '
                'Build it there, or give --any-system to try it here.'
            )
        print(pack_tar(bundle, version))
        print(pack_deb(bundle, version, options.maintainer, folder))


if __name__ == '__main__':
    main()
