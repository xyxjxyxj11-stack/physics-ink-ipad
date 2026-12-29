"""Resolve only the configured iPad and matching Personal Team without printing IDs in status."""
from pathlib import Path
import json, os, plistlib, subprocess, sys

APP='com.lzy.PhysicsInk.Pad'
LOCAL=Path(__file__).resolve().parents[1]/'LocalDevice.txt'
TARGET=os.getenv('PHYSICS_INK_IPAD','').strip() or (LOCAL.read_text().strip() if LOCAL.exists() else '')

def device():
    if not TARGET:raise SystemExit("请在 LocalDevice.txt 中填写已配对的 iPad 名称。")
    raw=subprocess.check_output(['xcrun','devicectl','list','devices','--json-output','-'],stderr=subprocess.DEVNULL)
    candidates=[d for d in json.loads(raw)['result']['devices']
                if d.get('deviceProperties',{}).get('name','').casefold()==TARGET.casefold()
                and d.get('hardwareProperties',{}).get('productType','').startswith('iPad')]
    if len(candidates)>1:
        raise SystemExit('多台 iPad 同名，取消本次操作。')
    return candidates[0] if candidates else {}

def profile():
    base=Path('~/Library/Developer/Xcode/UserData/Provisioning Profiles').expanduser()
    for f in sorted(base.glob('*.mobileprovision'),key=lambda x:-x.stat().st_mtime):
        try:
            d=plistlib.loads(subprocess.check_output(['security','cms','-D','-i',str(f)],stderr=subprocess.DEVNULL))
        except (OSError,subprocess.CalledProcessError,plistlib.InvalidFileException):continue
        ident=d.get('Entitlements',{}).get('application-identifier','')
        if 'iOS' in d.get('Platform',[]) and d.get('LocalProvision') and ident.endswith('.'+APP):
            return d['TeamIdentifier'][0]
    return None

def usb_present(udid):
    return bool(udid and udid in subprocess.check_output(['idevice_id','-l'],text=True).splitlines())

if __name__=='__main__':
    if '--team' in sys.argv:
        print(profile() or '')
        sys.exit()
    d=device()
    p=d.get('deviceProperties',{})
    udid=d.get('hardwareProperties',{}).get('udid','')
    if '--udid' in sys.argv:
        print(udid)
        sys.exit()
    if '--usb' in sys.argv:
        sys.exit(0 if usb_present(udid) else 1)
    print({k:v for k,v in p.items() if k in ('osVersionNumber','ddiServicesAvailable','developerModeStatus')},
          {k:v for k,v in d.get('connectionProperties',{}).items() if k in ('transportType','pairingState','tunnelState')})
