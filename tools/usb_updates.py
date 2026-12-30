"""Foreground updater for this owner's paired iPad. No startup or scheduled service.

Only a higher numbered ipad-bN tag on the private repository's main history
may be installed. The Mac build recipe, project, install helper, provisioning
and credentials stay local. Swift sources and offline resources come from
the tagged commit. A normal main-branch commit never triggers installation.
"""
import argparse
import datetime
import fcntl
import io
import json
import math
import os
from pathlib import Path, PurePosixPath
import plistlib
import re
import shutil
import subprocess as sp
import sys
import tarfile
import tempfile
import time
import uuid

BASE=Path(__file__).resolve().parents[1]
REPO='https://github.com/xyxjxyxj11-stack/physics-ink-ipad.git'
BUNDLE='com.lzy.PhysicsInk.Pad'
PKG='物理板书.swiftpm'
TAG=re.compile(r'refs/tags/ipad-b([1-9]\d{0,7})$')
OID=re.compile(r'[a-f0-9]{40}$')
USB=BASE/'tools/paired-install.sh'
STATE=BASE/'tmp/updates'
INTERVAL=900

class Stop(Exception):
    """Actionable message without identifiers or account information."""

def app_title(build):
    return '书圣模拟器' if int(build)>=13 else '物理板书'

def run(args,timeout=35,ok=(0,),cwd=BASE,log=None):
    env=dict(os.environ,GIT_TERMINAL_PROMPT='0',GH_PROMPT_DISABLED='1',LC_ALL='en_US.UTF-8')
    try:
        p=sp.run(args,cwd=cwd,env=env,stdin=sp.DEVNULL,stdout=sp.PIPE,stderr=sp.PIPE,timeout=timeout)
    except sp.TimeoutExpired:
        raise Stop('连接或构建超时。保留现有安装，稍后重试。') from None
    if p.returncode not in ok:
        if log:
            log.write_bytes(p.stdout+p.stderr)
        raise Stop('操作未完成。请检查配对、GitHub 权限和签名，原应用不会被卸载。')
    return p

def git(*args,timeout=75):
    return run(['git','-c','credential.helper=','-c','credential.helper=!gh auth git-credential',
        '-c','http.version=HTTP/1.1','-c','protocol.file.allow=never',
        '-c','core.hooksPath=/dev/null','--no-replace-objects',*args],timeout=timeout).stdout

def latest_ref(raw):
    found={}
    for line in raw.splitlines():
        fields=line.split()
        if len(fields)!=2:continue
        oid,name=fields
        match=TAG.fullmatch(name)
        if match and OID.fullmatch(oid):
            k=int(match[1])
            if k in found:raise Stop('检测到重复发布标记，已停止。')
            found[k]=oid
    if not found:raise Stop('仓库暂时没有发布可安装的版本。')
    version=max(found)
    return version,found[version]

def newest():
    data=git('ls-remote','--refs',REPO,'refs/tags/ipad-b*')
    return latest_ref(data.decode('ascii'))

def release(build,oid):
    if not 0<build<=99999999 or not OID.fullmatch(oid):raise Stop('版本格式无效。')
    local='refs/physics-ink/releases/b'+str(build)
    main='refs/physics-ink/main'
    git('fetch','--no-tags','--no-write-fetch-head','--no-recurse-submodules',REPO,
        'refs/tags/ipad-b'+str(build)+':'+local,'refs/heads/main:'+main,timeout=200)
    if git('rev-parse','--verify',local).decode().strip()!=oid:
        raise Stop('发布标记在检查期间发生变化，取消安装。')
    commit=git('rev-parse','--verify',local+'^{commit}').decode().strip()
    if not OID.fullmatch(commit):raise Stop('版本来源不明。')
    git('merge-base','--is-ancestor',commit,main)
    # Local native project and privacy settings must match the reviewed build
    # recipe. No downloaded scripts, build steps or developer settings execute.
    project='PhysicsInk.xcodeproj/project.pbxproj'
    src=git('show',commit+':'+project)
    def normalized(p):
        return re.sub(rb'CURRENT_PROJECT_VERSION = [0-9]+;',b'CURRENT_PROJECT_VERSION = x;',p)
    numbers=re.findall(rb'CURRENT_PROJECT_VERSION = ([0-9]+);',src)
    if not numbers or {int(x) for x in numbers}!={build}:
        raise Stop('标记与工程版本号不一致。')
    if normalized(src)!=normalized((BASE/project).read_bytes()) or git('show',commit+':Info.plist')!=(BASE/'Info.plist').read_bytes():
        raise Stop('新版更换了工程配置。请更新 Mac 端开发工程。')
    return commit

def extract_payload(raw,folder):
    total=0
    count=0
    seen=set()
    with tarfile.open(fileobj=io.BytesIO(raw),mode='r:') as archive:
        for item in archive:
            path=PurePosixPath(item.name)
            if (path.is_absolute() or not path.parts or path.parts[0]!=PKG or '..' in path.parts
                    or '\\' in str(path) or any(part.startswith('.') for part in path.parts)):
                raise Stop('更新资源路径无效。')
            if len(path.parts)>1 and path.parts[1] not in ('Core','App','Assets'):
                raise Stop('更新内容超出应用范围。')
            if item.isdir():continue
            if (not item.isfile() or len(path.parts)<3 or item.mode&0o111 or
                    (path.parts[1]=='Core' and path.suffix!='.swift') or
                    (path.parts[1]=='App' and path.suffix not in {'.swift','.json','.png','.xcprivacy'})):
                raise Stop('更新内容含不支持的资源。')
            total+=item.size;count+=1
            if item.size>48*1024*1024 or total>140*1024*1024 or count>1200:
                raise Stop('更新包超出允许的大小。')
            key=str(path).casefold()
            if key in seen:raise Stop('更新资源重名。')
            seen.add(key)
            dest=folder/path
            dest.parent.mkdir(exist_ok=True,parents=True)
            with archive.extractfile(item) as src,dest.open('xb') as out:
                shutil.copyfileobj(src,out)
    for name in ['App/PhysicsInkApp.swift','App/PrivacyInfo.xcprivacy','Assets/Edexcel.json',
                 'Assets/Web/ink.js','Core/ReleaseInfo.swift','Core/PageEngine.swift']:
        if not (folder/PKG/name).is_file():raise Stop('更新资源不完整。')

def prepare(folder,build,commit):
    payload=git('archive','--format=tar',commit,'--',PKG+'/App',PKG+'/Assets',PKG+'/Core',timeout=150)
    extract_payload(payload,folder)
    del payload
    for name in ['Info.plist','Signing.xcconfig','PhysicsInk.xcodeproj/project.pbxproj',
                 'tools/build.zsh','tools/ipad_status.py','tools/check_fonts.py','tools/font_inventory.json']:
        dest=folder/name
        dest.parent.mkdir(exist_ok=True,parents=True)
        shutil.copyfile(BASE/name,dest)
    pbx=folder/'PhysicsInk.xcodeproj/project.pbxproj'
    pbx.write_text(re.sub(r'CURRENT_PROJECT_VERSION = [0-9]+;',f'CURRENT_PROJECT_VERSION = {build};',pbx.read_text()))
    (folder/'LocalSigning.xcconfig').touch()
    try:run(['/bin/zsh','tools/build.zsh','--generic'],cwd=folder,timeout=720)
    except Stop:
        log=folder/'tmp/work/build.log'
        if log.exists():shutil.copyfile(log,STATE/'build-error.log')
        raise
    staged=folder/'PhysicsInk.app'
    app=folder/'tmp/derived/Build/Products/Release-iphoneos/PhysicsInk.app'
    run(['/usr/bin/ditto','--norsrc','--noextattr',app,staged],timeout=90)
    info=plistlib.loads((staged/'Info.plist').read_bytes())
    if info.get('CFBundleIdentifier')!=BUNDLE or int(info['CFBundleVersion'])!=build:
        raise Stop('签名包与目标版本不符，已取消。')
    run([USB,'--check',staged],timeout=100,log=STATE/'validation.log')
    return staged

def version():
    text=run([USB,'--status']).stdout.decode()
    m=re.fullmatch(re.escape(BUNDLE)+r' installed\s+[\d.]+\s+build (\d+)\s*',text)
    if not m:raise Stop('请先完成首次安装。')
    return int(m[1])

def checked_notice(obj,now):
    if (not isinstance(obj,dict) or set(obj)!={'schema','build','automatic','active','request','published'}
        or type(obj['schema']) is not int or obj['schema']!=1 or type(obj['build']) is not int or obj['build']<=0
        or type(obj['active']) is not bool or type(obj['automatic']) is not bool
        or type(obj['published']) not in (int,float) or not math.isfinite(obj['published'])
        or type(obj['request']) is not str):
        raise Stop('未能确认应用更新设置。')
    if obj['request']:
        try:
            if str(uuid.UUID(obj['request']))!=obj['request'].lower():raise ValueError()
        except ValueError:raise Stop('单次更新请求无效。') from None
    if obj['published']>now+300 or obj['published']<now-7*86400:
        raise Stop(f"更新设置已过期，请打开{app_title(obj['build'])}后再退到主屏幕。")
    if obj['active']:raise Stop(f"{app_title(obj['build'])}正在使用。回到主屏幕后将继续。")
    if not obj['automatic'] and (not obj['request'] or now-obj['published']>=86400):
        raise Stop('自动更新已关闭。可以在「更多 → 更新与反馈」请求一次更新。')
    return obj

def ready():
    target=run([sys.executable,'tools/ipad_status.py','--udid']).stdout.decode().strip()
    if not re.fullmatch('[a-fA-F0-9-]{16,54}',target):
        raise Stop('等待指定的 iPad。')
    devices=run(['idevice_id','-l']).stdout.decode().splitlines()
    if target not in devices:raise Stop('请用数据线连接已配对的 iPad。')
    # Use the OS decision on paired access. A sleeping display is not a proxy
    # for app state. Never replace an explicit, current idle notice with a guess.
    try:r=run([USB,'--update-status'],ok=(0,3))
    except Stop:
        raise Stop('无法读取更新状态。请确认设备连接，必要时解锁 iPad。') from None
    if r.returncode==3:
        # A paired iPad can report a successful upgrade before the first
        # launch. Do not ask the owner to reinstall or enable updates blindly.
        installed=version()
        if installed>=3:
            raise Stop(f'已安装「{app_title(installed)}」构建 {installed}。请在 iPad 上打开一次深绿色 v₀ 图标，再回到主屏幕。无需重装。')
        raise Stop('这个旧版还不支持自动更新。请在原 Mac 双击「更新书圣模拟器.command」（原「更新物理板书.command」），再打开应用一次。')
    d=checked_notice(json.loads(r.stdout),time.time())
    if d['build']!=version():raise Stop('版本已变化。请打开更新后的应用并回到主屏幕。')
    return target,d

def authorize(start,last,build):
    if start!=last:raise Stop('书写、连接或更新设置有变化，已暂停安装。')
    if build<=last[1]['build']:raise Stop('不会重装或降级已有版本。')

def update(start,tag):
    build,oid=tag
    installed=start[1]['build']
    if build<installed:return f'当前构建 {installed} 高于最新发布的构建 {build}，保留当前版本。'
    if build==installed:return f'已是最新发布版本，构建 {installed}。'
    print(f'发现构建 {build}，正在本机编译和核对签名。',flush=True)
    commit=release(build,oid)
    with tempfile.TemporaryDirectory(prefix='PhysicsInk-release-') as folder:
        app=prepare(Path(folder),build,commit)
        if newest()!=tag:raise Stop('远端版本发生变化，将重新检查。')
        # Never install against a stale setting or while a lesson is in progress.
        authorize(start,ready(),build)
        run([USB,'--install',app],timeout=220,log=STATE/'install-error.log')
        if version()!=build:raise Stop('安装回执不一致。请打开应用核对版本。')
    return f'已升级到构建 {build}。现在可以打开书圣模拟器。'

def watch(once):
    last='';nextcheck=0;prior=None;message=''
    while True:
        try:
            observed=ready()
            request=observed[1]['request']
            signature=(observed[0],observed[1]['build'],request)
            if signature!=prior or time.monotonic()>=nextcheck:
                message=update(observed,newest())
                prior=signature
                nextcheck=time.monotonic()+INTERVAL
            if message!=last or once:print(message,flush=True)
            last=message
            if once:return
        except (OSError,ValueError,Stop) as exc:
            prior=None
            message=str(exc) if isinstance(exc,Stop) else '设备暂不可读或网络异常，已暂停本次更新。'
            if once:raise Stop(message)
            if message!=last:print(message,flush=True)
            last=message
        time.sleep(15 if time.monotonic()>=nextcheck else 45)

def main():
    parser=argparse.ArgumentParser()
    mode=parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--check',action='store_true',help='verify a release without installing')
    mode.add_argument('--prepare',action='store_true',help='build and verify a release without installing')
    mode.add_argument('--once',action='store_true',help='check this paired iPad once')
    mode.add_argument('--watch',action='store_true',help='foreground checker, stop by closing its window')
    a=parser.parse_args()
    os.umask(0o077)
    STATE.mkdir(parents=True,exist_ok=True)
    with (STATE/'lock').open('w') as lock:
        try:fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        except BlockingIOError:raise Stop('更新器已在运行。') from None
        if a.check or a.prepare:
            build,oid=newest()
            commit=release(build,oid)
            print(f'发布构建 {build}，来源 {commit[:12]}，已核对主分支和构建设置。')
            if a.prepare:
                with tempfile.TemporaryDirectory(prefix='PhysicsInk-verify-') as folder:
                    prepare(Path(folder),build,commit)
                    print('已从 GitHub 发布版本重新构建并核对签名，未改动设备。')
        else:
            if not a.once:
                print('书圣模拟器更新器 · 保持窗口打开即可检查新版，按 Control-C 停止。',flush=True)
            watch(a.once)

if __name__=='__main__':
    try:main()
    except KeyboardInterrupt: print('\n已停止。')
    except Stop as exc:sys.exit(str(exc))
