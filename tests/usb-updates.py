"""No pairing or network. Test the foreground updater using synthetic states."""
import io, json, tarfile, unittest, tempfile, sys, plistlib
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'tools'))
import usb_updates as u
import subprocess as sp

NOW=1890000100
TAG=(4,'a'*40)
SAMPLE=dict(schema=1,build=3,automatic=True,active=False,request='',published=NOW)
START=('FAKE-UNIT-TEST',SAMPLE)
REQUEST='500F8F76-66E7-45D3-8AAC-E7A0383AFEDD'
class UpdateTests(unittest.TestCase):
    def test_name_follows_installed_build_during_migration(self):
        for build,title in [(11,'物理板书'),(12,'物理板书'),(13,'书圣模拟器'),(14,'书圣模拟器'),(15,'书圣模拟器')]:
            with self.subTest(build=build),self.assertRaisesRegex(u.Stop,title+'正在使用'):
                u.checked_notice(dict(SAMPLE,build=build,active=True),NOW)

    def test_paired_idle_not_display_state(self):
        target='A'*24
        def read(args,**kwargs):
            if '--udid' in args:return sp.CompletedProcess(args,0,target.encode())
            if args[0]=='idevice_id':return sp.CompletedProcess(args,0,(target+'\n').encode())
            if '--update-status' in args:return sp.CompletedProcess(args,0,json.dumps(SAMPLE).encode())
            if '--status' in args:return sp.CompletedProcess(args,0,(u.BUNDLE+' installed  1.0  build 3\n').encode())
            self.fail('Unexpected call when checking an idle app')
        with patch.object(u,'run',side_effect=read),patch.object(u.time,'time',return_value=NOW):
            self.assertEqual(u.ready(),(target,SAMPLE))
    def test_inaccessible_idle_notice(self):
        target='B'*24
        with patch.object(u,'run',side_effect=[sp.CompletedProcess([],0,target.encode()),
                sp.CompletedProcess([],0,target.encode()),u.Stop('denied')]),self.assertRaisesRegex(u.Stop,'无法读取更新状态'):
            u.ready()
    def test_first_open_is_not_reinstall(self):
        target='B'*24
        for build in [1,3,5,10,11,13,14,15]:
            calls=[sp.CompletedProcess([],0,target.encode()),sp.CompletedProcess([],0,target.encode()),
                   sp.CompletedProcess([],3,b''),sp.CompletedProcess([],0,(u.BUNDLE+f' installed  1.0  build {build}\n').encode())]
            with self.subTest(build=build),patch.object(u,'run',side_effect=calls) as run, \
                 patch.object(u,'newest') as newest,patch.object(u,'update') as update:
                with self.assertRaises(u.Stop) as blocked:u.watch(True)
                text=str(blocked.exception)
                self.assertIn(f'构建 {build}' if build>=3 else '这个旧版',text)
                self.assertIn('无需重装' if build>=3 else '更新物理板书.command',text)
                self.assertEqual(run.call_count,4)
                self.assertEqual(run.call_args.args[0],[u.USB,'--status'])
                newest.assert_not_called();update.assert_not_called()
    def test_wait_does_not_invent_success(self):
        # The last result is kept until the next real release query.
        with patch.object(u,'ready',return_value=START),patch.object(u,'newest',return_value=(2,TAG[1])) as newest, \
             patch.object(u.time,'monotonic',return_value=10),patch.object(u.time,'sleep',side_effect=[None,KeyboardInterrupt]), \
             patch('builtins.print') as display,self.assertRaises(KeyboardInterrupt):
            u.watch(False)
        newest.assert_called_once()
        display.assert_called_once()
        self.assertIn('保留当前版本',display.call_args.args[0])
    def test_disabled_requests(self):
        self.assertEqual(u.checked_notice(SAMPLE,NOW),SAMPLE)
        once=dict(SAMPLE,automatic=False,request=REQUEST)
        self.assertEqual(u.checked_notice(once,NOW),once)
        for invalid in (dict(automatic=False),dict(active=True),dict(request='!!!'),dict(schema=2),
                dict(build=0),dict(build=True),dict(automatic='true'),dict(active=0),dict(published=True),
                dict(schema=True),dict(published=float('nan')),dict(published=NOW-8*86400),
                dict(published=NOW+301),dict(automatic=False,request=REQUEST,published=NOW-86400),
                dict(automatic=False,request=REQUEST,published=NOW-86401),
                dict(extra='sample')):
            with self.subTest(change=invalid),self.assertRaises(u.Stop):
                u.checked_notice(dict(SAMPLE,**invalid),NOW)
    def test_tags(self):
        lines=['ipad-b1','ipad-b4','ipad-b3','ipad-b300-dev','ipad-b04','dev','v5.0.0']
        result=u.latest_ref('\n'.join('a'*40+' refs/tags/'+k for k in lines))
        self.assertEqual(result,TAG)
        for data in ('bad refs/tags/ipad-b7','1 refs/tags/ipad-b2','a'*40+' refs/tags/ipad-b2-rc1',''):
            with self.assertRaises(u.Stop):u.latest_ref(data)
    def test_only_newer(self):
        u.authorize(START,START,4)
        for n in [0,1,2,3]:
            with self.assertRaises(u.Stop):u.authorize(START,START,n)
        for last in [('other',SAMPLE),('FAKE-UNIT-TEST',dict(SAMPLE,active=True)),
                     ('FAKE-UNIT-TEST',dict(SAMPLE,published=NOW+2)),
                     ('FAKE-UNIT-TEST',dict(SAMPLE,automatic=False))]:
            with self.assertRaises(u.Stop):u.authorize(START,last,4)
    def test_unchanged(self):
        with patch.object(u,'run') as run:
            for n in [1,2,3]:self.assertIn('最新',u.update(START,(n,TAG[1])))
            run.assert_not_called()
    def test_stops_during_build(self):
        with patch.object(u,'release',return_value='a'*40),patch.object(u,'prepare',return_value=Path('fake.app')), \
            patch.object(u,'newest',return_value=TAG),patch.object(u,'ready',return_value=(START[0],dict(SAMPLE,active=True))), \
            patch.object(u,'run') as run,self.assertRaises(u.Stop):
            u.update(START,TAG)
        run.assert_not_called()
    def test_changed_tag(self):
        with patch.object(u,'release',return_value='a'*40),patch.object(u,'prepare',return_value=Path('fake.app')), \
             patch.object(u,'newest',return_value=(4,'b'*40)),patch.object(u,'run') as run,self.assertRaises(u.Stop):
            u.update(START,TAG)
        run.assert_not_called()
    def test_reject_wrong_team(self):
        with patch.object(u,'release',return_value='a'*40),patch.object(u,'prepare',side_effect=u.Stop('validation failed')), \
             patch.object(u,'run') as run,self.assertRaises(u.Stop):
            u.update(START,TAG)
        run.assert_not_called()
    def test_update_flow(self):
        with patch.object(u,'release',return_value='a'*40),patch.object(u,'prepare',return_value=Path('fake.app')), \
             patch.object(u,'newest',return_value=TAG),patch.object(u,'ready',return_value=START), \
             patch.object(u,'run') as run,patch.object(u,'version',return_value=4):
            self.assertIn('已升级',u.update(START,TAG))
            run.assert_called_once()
            self.assertEqual(run.call_args.args[0],[u.USB,'--install',Path('fake.app')])
    def test_bad_payloads(self):
        for entry,kind in [('../name',tarfile.REGTYPE),('/tmp/not-ink',tarfile.REGTYPE),
                (u.PKG+'/Core/../../too-far.swift',tarfile.REGTYPE),(u.PKG+'/App/file.swift',tarfile.SYMTYPE),
                (u.PKG+'/App/extra.sh',tarfile.REGTYPE),(u.PKG+'/Assets/link',tarfile.LNKTYPE),
                ('tools/random.py',tarfile.REGTYPE)]:
            with self.subTest(name=entry),tempfile.TemporaryDirectory() as tmp:
                b=io.BytesIO()
                with tarfile.open(fileobj=b,mode='w') as out:
                    record=tarfile.TarInfo(entry);record.type=kind;out.addfile(record)
                with self.assertRaises(u.Stop):u.extract_payload(b.getvalue(),Path(tmp))
                self.assertEqual(list(Path(tmp).iterdir()),[])
    def test_working_files_as_tar(self):
        b=io.BytesIO()
        for key in ['Core','App','Assets']:
            self.assertTrue((u.BASE/u.PKG/key).is_dir())
        with tarfile.open(fileobj=b,mode='w') as out:
            for key in ['Core','App','Assets']:out.add(u.BASE/u.PKG/key,arcname=u.PKG+'/'+key)
        with tempfile.TemporaryDirectory() as tmp:
            u.extract_payload(b.getvalue(),Path(tmp))
            self.assertEqual((Path(tmp)/u.PKG/'Assets/Edexcel.json').read_bytes(),(u.BASE/u.PKG/'Assets/Edexcel.json').read_bytes())
            self.assertFalse((Path(tmp)/'tools').exists())
if __name__=='__main__':unittest.main(verbosity=2)
