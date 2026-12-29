"""Run from the project root on a Mac with the iPadOS 27 SDK. No device access."""
import subprocess, os, shutil, plistlib, tempfile, sys
from pathlib import Path
sdk=Path(subprocess.check_output(["xcrun","--sdk","macosx","--show-sdk-path"],text=True).strip())
support=sdk/'System/iOSSupport'
src=Path('物理板书.swiftpm')
out=Path('tmp/ui-layout')
out.mkdir(parents=True,exist_ok=True)
with tempfile.TemporaryDirectory(prefix='InkUI-') as folder:
    tmp=Path(folder).resolve()
    exe=tmp/'BoardUI.app/Contents/MacOS/BoardUI'
    content=exe.parents[1]
    exe.parent.mkdir(parents=True)
    shutil.copytree(src/'Assets',content/'Resources/Assets')
    info=dict(CFBundleName='BoardUI', CFBundleIdentifier='com.testonly.inkpreview.board',CFBundleExecutable='BoardUI',CFBundlePackageType='APPL',CFBundleVersion='ui-test',LSBackgroundOnly=True,CFBundleDevelopmentRegion='zh-Hans')
    info['UIApplicationSceneManifest']={'UIApplicationSupportsMultipleScenes':False,'UISceneConfigurations':{'UIWindowSceneSessionRoleApplication':[{'UISceneConfigurationName':'Check','UISceneDelegateClassName':'BoardUI.TestScene'}]}}
    (content/'Info.plist').write_bytes(plistlib.dumps(info))
    files=[]
    url='URL(fileURLWithPath:"'+str(tmp)+'",isDirectory:true)'
    for source in sorted([*(src/'Core').glob('*.swift'),*(src/'App').glob('*.swift')]):
        code=source.read_text().replace('@main struct PhysicsInkApp:App','struct PhysicsInkApp:App')
        code=code.replace('try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)',url).replace('URL.documentsDirectory',url).replace('root:URL = .documentsDirectory','root:URL = '+url)
        code=code.replace('UserDefaults.standard','Testing.defaults').replace('store:UserDefaults = .standard','store:UserDefaults = Testing.defaults')
        if any(x in code for x in ['.applicationSupportDirectory','.documentDirectory','.documentsDirectory','UserDefaults.standard','store:UserDefaults = .standard']):
            raise RuntimeError('Storage isolation failed in '+source.name)
        dst=tmp/source.name
        dst.write_text(code)
        files.append(dst)
    subprocess.run(['xcrun','--sdk','macosx','swiftc','-swift-version','5','-parse-as-library',
        '-module-name','BoardUI','-target','arm64-apple-ios18.0-macabi','-sdk',sdk,
        '-I',support/'usr/include','-F',support/'System/Library/Frameworks','-L',support/'usr/lib',
        '-o',exe,*files,'tests/science-fixture.swift','tests/ui-document.swift','tests/ui-layout.swift'],check=True)
    env=dict(os.environ,TMPDIR=str(tmp)+'/',HOME=str(tmp),CFFIXED_USER_HOME=str(tmp),TEST_DIR=str(tmp))
    res=subprocess.run([exe],env=env,timeout=180)
    if res.returncode:sys.exit(res.returncode)
    images=sorted(tmp.glob('*.png'))
    if len(images)!=39:raise RuntimeError('Incomplete native scene captures: '+str(len(images)))
    for image in images:shutil.copyfile(image,out/image.name)
