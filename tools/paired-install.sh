#!/bin/sh
# Fallback for an already paired USB iPad. The default is a single-app lookup.
# Use --check or --install with this project's Xcode-signed .app directory.
set -eu
umask 077
cd "$(dirname "$0")/.."
exec /usr/bin/python3 - "$@" <<'PY'
import datetime
import json
import os
from pathlib import Path
import plistlib
import shlex
import subprocess as sp
import sys
import tempfile
import struct

BUNDLE = 'com.lzy.PhysicsInk.Pad'
root = Path.cwd()
args = sys.argv[1:] or ['--status']
mode = args[0]
checks_app = mode in ('--check', '--install')
if not ((checks_app and len(args) == 2) or
        (mode in ('--report','--status','--update-status') and len(args) == 1)):
    sys.exit('Usage: tools/paired-install.sh [--status | --report | --update-status | --check Xcode.app | --install Xcode.app]')

def require(condition, reason):
    if not condition:
        sys.exit(reason)

def run(cmd, **kw):
    try:
        return sp.run(cmd, check=True, **kw)
    except sp.CalledProcessError as exc:
        sys.exit(f'{Path(cmd[0]).name} exited with status {exc.returncode}.')

def captured(cmd, **kw):
    return run(cmd, stdout=sp.PIPE, **kw).stdout

def profile_check(app, udid):
    require(app.is_dir() and app.suffix == '.app', 'Provide the signed iPadOS .app folder from Xcode.')
    info = plistlib.loads((app/'Info.plist').read_bytes())
    require(info.get('CFBundleIdentifier') == BUNDLE, 'Unexpected app. Only PhysicsInk is accepted.')
    require(info.get('CFBundlePackageType') == 'APPL' and 2 in info.get('UIDeviceFamily', [])
            and 'iPhoneOS' in info.get('CFBundleSupportedPlatforms', []),
            'Expected a physical iPad build.')
    version = info.get('CFBundleVersion')
    require(isinstance(version, str) and version, 'Missing build number.')
    profile = app/'embedded.mobileprovision'
    require(profile.is_file(), 'Missing embedded provisioning profile.')
    run(['/usr/bin/codesign','--verify','--deep','--strict',app])
    ent = plistlib.loads(captured(['/usr/bin/codesign','-d','--entitlements','-','--xml',app],
                                   stderr=sp.DEVNULL))
    prov = plistlib.loads(captured(['/usr/bin/security','cms','-D','-i',profile]))
    team = ent.get('com.apple.developer.team-identifier')
    ident = ent.get('application-identifier')
    require(team and team in prov.get('TeamIdentifier',[]) and ident == team+'.'+BUNDLE,
            'Application identifier or signing team does not match the profile.')
    allowed = prov.get('Entitlements',{}).get('application-identifier','')
    require(allowed == ident or (allowed.endswith('*') and ident.startswith(allowed[:-1])),
            'Profile does not cover this app.')
    require('iOS' in prov.get('Platform',[]) and
            udid.lower() in [s.lower() for s in prov.get('ProvisionedDevices',[])],
            'The selected iPad is not in this iOS profile. Sign with Xcode for this device.')
    expire = prov['ExpirationDate'].replace(tzinfo=datetime.timezone.utc)
    require(expire > datetime.datetime.now(datetime.timezone.utc), 'Provisioning profile expired.')
    print(f'Validated {BUNDLE} build {version}. Profile expires {expire.astimezone().isoformat()}.', flush=True)
    return version

def main():
    udid = captured([sys.executable,'tools/ipad_status.py','--udid']).decode().strip()
    require(udid and all(c in '0123456789abcdefABCDEF-' for c in udid),
            'No configured iPad. Connect it via USB and approve pairing first.')
    env = dict(os.environ, PHYSICS_IPAD=udid)
    if checks_app:
        app = Path(args[1]).resolve()
        env['PHYSICS_VERSION'] = profile_check(app, udid)
    base = root/'tmp/paired'
    base.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='run-', dir=base) as work:
        helper = Path(work)/'physics-ink-usb'
        flags = shlex.split(captured(['pkg-config','--cflags','--libs',
                                     'libimobiledevice-1.0','libplist-2.0']).decode())
        run(['/usr/bin/clang','-std=gnu11','-Wall','-Wextra','-O2'] +
            (['-DSIGNED_BUILD'] if checks_app else []) +
            ['tools/paired_install.c','-o',helper]+flags)
        if mode == '--status':
            run([helper,mode], env=env, stdin=sp.DEVNULL)
        elif mode == '--update-status':
            # The read-only helper emits only validated JSON. Preserve exit 3
            # for an absent settings file, distinct from a transport error.
            result = sp.run([helper, mode], env=env, stdin=sp.DEVNULL)
            sys.exit(result.returncode if result.returncode in (0, 3) else 1)
        elif mode == '--report':
            raw = captured([helper,mode], env=env, stdin=sp.DEVNULL)
            print(json.dumps(json.loads(raw), ensure_ascii=False, indent=2))
        else:
            # Transfer the .app as a development build, preserving its signed files.
            # Only the local Xcode build may be staged. Never stage any links.
            with tempfile.TemporaryFile(dir=work) as payload:
                for file in sorted(app.rglob('*')):
                    require(not file.is_symlink(), 'Unexpected symbolic link in app bundle.')
                    relative=str(file.relative_to(app)).encode()
                    require(len(relative)<2048 and not relative.startswith(b'/') and b'..' not in relative,'Unexpected name')
                    is_dir=file.is_dir()
                    require(is_dir or file.is_file(),'Unexpected file type in app bundle.')
                    content=b'' if is_dir else file.read_bytes()
                    payload.write(struct.pack('=IIQ',int(is_dir),len(relative),len(content)))
                    payload.write(relative)
                    payload.write(content)
                payload.write(struct.pack('=IIQ',0,0,0))
                print(f'Prepared Xcode development build ({payload.tell()} bytes).',flush=True)
                if mode == '--install':
                    payload.seek(0)
                    run([helper,mode], env=env, stdin=payload)
                else:
                    print('Local checks complete. No device write requested.')

try:
    main()
except (OSError, ValueError, KeyError, plistlib.InvalidFileException) as exc:
    sys.exit(f'Could not validate or process the local build or report ({type(exc).__name__}).')
PY
