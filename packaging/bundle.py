#!/usr/bin/env python3
"""Puts AsheronWeb and everything it needs in one folder. Used by appimage.sh, on Arch Linux.
   bundle.py INSTALLED_BINARY FOLDER"""
import glob, os, re, shutil, subprocess, sys, json
from pathlib import Path

binary, out = Path(sys.argv[1]), Path(sys.argv[2])
QT = Path('/usr/lib/qt6')
here = Path(__file__).resolve().parent
run = lambda *a: subprocess.run(a, capture_output=True, text=True, check=True).stdout

# Loaded by name while running, so nothing lists them as needed.
LATER = ['libsoftokn3.so', 'libfreebl3.so', 'libfreeblpriv3.so', 'libnssckbi.so', 'libssl.so.3', 'libcrypto.so.3', 'libXcursor.so.1', 'libXss.so.1',
         'libpci.so.3', 'libEGL.so.1', 'libGLESv2.so.2', 'libGL.so.1', 'libGLX.so.0', 'libOpenGL.so.0', 'libwayland-egl.so.1', 'libwayland-cursor.so.0']
# Part of the graphics driver.
DRIVER = re.compile(r'lib(gbm)\.so')   # AppRun has the same names
PLUGINS = ['platforms/libqxcb.so', 'platforms/libqwayland*.so', 'platforms/libqoffscreen.so', 'wayland-*-client/*.so', 'wayland-shell-integration/*.so', 'xcbglintegrations/*.so',
           'imageformats/libq*.so', 'iconengines/libqsvgicon.so', 'sqldrivers/libqsqlite.so', 'tls/*.so', 'platforminputcontexts/*.so', 'platformthemes/libqxdgdesktopportal.so']

shutil.rmtree(out, ignore_errors=True)
for d in ('bin', 'lib', 'qt/libexec', 'fonts', 'licenses'):
    (out / d).mkdir(parents=True)
sources = [binary]                                # files whose needs are looked up
shutil.copy2(binary, out / 'bin/asheronweb')

def take(source, target):
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, target)
    if '.so' in target.name or os.access(source, os.X_OK):
        sources.append(Path(source))

for pattern in PLUGINS:
    for f in glob.glob(str(QT / 'plugins' / pattern)):
        take(f, out / 'qt/plugins' / Path(f).relative_to(QT / 'plugins'))
for m in json.loads(run(str(QT / 'qmlimportscanner'), '-rootPath', str(here.parent / 'qml'), '-importPath', str(QT / 'qml'))):
    if 'path' not in m:
        continue
    folder = Path(m['path'])
    for f in folder.iterdir():                    # other modules in it come by themselves
        if f.is_file() and not f.name.endswith(('.qmltypes', '.a', '.prl')):
            take(f, out / 'qt/qml' / f.relative_to(QT / 'qml'))
    for sub in folder.iterdir():
        if sub.is_dir() and not (sub / 'qmldir').exists():
            shutil.copytree(sub, out / 'qt/qml' / sub.relative_to(QT / 'qml'), dirs_exist_ok=True)

take(QT / 'QtWebEngineProcess', out / 'qt/libexec/QtWebEngineProcess.real')
helper = out / 'qt/libexec/QtWebEngineProcess'
helper.write_text('#!/bin/sh\nD=$(dirname "$(readlink -f "$0")")\nexec "$D/../../lib/ld-linux-x86-64.so.2" --library-path "$ASHERONWEB_LIBS" --argv0 QtWebEngineProcess "$D/QtWebEngineProcess.real" "$@"\n')
helper.chmod(0o755)
shutil.copytree('/usr/share/qt6/resources', out / 'qt/resources')
shutil.copytree('/usr/share/qt6/translations/qtwebengine_locales', out / 'qt/translations/qtwebengine_locales')
for f in (out / 'qt/resources').glob('*devtools_resources.debug*'):
    f.unlink()
# Qt looks for this next to the running program, and that is the loader.
(out / 'lib/qt.conf').write_text('[Paths]\nPrefix=../qt\nPlugins=plugins\nQmlImports=qml\nLibraryExecutables=libexec\nData=.\nTranslations=translations\n')

for name in LATER:
    found = next((p for p in (Path('/usr/lib') / name, Path('/usr/lib/nss') / name) if p.exists()), None)
    if not found:
        sys.exit(f'bundle.py: {name} is not here')
    take(found, out / 'lib' / name)
missing, libs = set(), {}
for s in sources:
    for line in subprocess.run(['ldd', str(s)], capture_output=True, text=True).stdout.splitlines():
        m = re.match(r'\s*(\S+) => (.+?)(?: \(0x\w+\))?$', line)
        if m and m[2].startswith('/') and '/' not in m[1]:   # the loader itself comes below
            libs[m[1]] = Path(m[2])
        elif m and 'not found' in m[2]:
            missing.add(m[1])
if missing:
    sys.exit(f'bundle.py: not found: {missing}')
for name, path in libs.items():
    m = DRIVER.match(name)
    target = out / 'lib' / (m[1] if m else '') / name
    target.parent.mkdir(exist_ok=True)
    shutil.copy2(path, target)
for name in ('ld-linux-x86-64.so.2', 'libdl.so.2', 'libpthread.so.0', 'librt.so.1', 'libresolv.so.2', 'libutil.so.1', 'libnss_dns.so.2', 'libnss_files.so.2', 'libmvec.so.1'):
    if Path('/usr/lib', name).exists():
        shutil.copy2(Path('/usr/lib', name), out / 'lib' / name)

font = run('fc-match', '-f', '%{family}\t%{file}', 'Material Symbols Rounded')
if 'Material Symbols Rounded' not in font.split('\t')[0]:
    sys.exit('bundle.py: the font Material Symbols is not here')
shutil.copy2(font.split('\t')[1], out / 'fonts/icons.ttf')

for f in list((out / 'lib').rglob('*.so*')) + list((out / 'qt').rglob('*.so')):
    f.chmod(0o755)
    subprocess.run(['strip', '--strip-unneeded', str(f)], stderr=subprocess.DEVNULL) if f.name != 'ld-linux-x86-64.so.2' else None

# What is in here, under which licence, and where its source is.
files = sorted({str(p.resolve()) for p in [*libs.values(), *sources[1:], Path(font.split('\t')[1])]})
packages = sorted(set(run('pacman', '-Qqo', *files).split()))
lines = []
for p in packages:
    info = run('env', 'LC_ALL=C', 'pacman', '-Qi', p)
    get = lambda key: re.search(rf'^{key}\s*: (.*)$', info, re.M)[1]
    lines.append(f'{p}  {get("Version")}\n    {get("Licenses")}\n    {get("URL")}\n    https://archlinux.org/packages/?name={p}')
    if Path('/usr/share/licenses', p).is_dir():
        shutil.copytree(Path('/usr/share/licenses', p), out / 'licenses' / p, dirs_exist_ok=True, ignore_dangling_symlinks=True)
if Path('/usr/share/licenses/spdx').is_dir():
    shutil.copytree('/usr/share/licenses/spdx', out / 'licenses/spdx', dirs_exist_ok=True)
(out / 'licenses/PACKAGES.txt').write_text('Programs from Arch Linux in this file, unchanged apart from removed debug symbols. Each page links to the build files and the source;\n'
    'older versions are at https://archive.archlinux.org/packages/\n\n' + '\n'.join(lines) + '\n')
shutil.copy2(here.parent / 'LICENSE', out / 'licenses/AsheronWeb.txt')
print(f'{len(libs)} libraries, {len(packages)} packages')
