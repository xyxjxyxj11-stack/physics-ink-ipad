# Show only non-identifying build metadata.
from pathlib import Path
import plistlib,subprocess
import ipad_status
profile=Path('tmp/derived/Build/Products/Release-iphoneos/PhysicsInk.app/embedded.mobileprovision')
if profile.is_file():
 p=plistlib.loads(subprocess.check_output(['security','cms','-D','-i',str(profile)]))
 print('Personal',p.get('LocalProvision'),'expiry UTC',p['ExpirationDate'],'iPad registered:',ipad_status.device().get('hardwareProperties',{}).get('udid','') in p.get('ProvisionedDevices',[]))
else:print('No profile')
