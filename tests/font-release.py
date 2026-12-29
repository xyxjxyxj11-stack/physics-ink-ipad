"""Exercise release guards against a synthetic bundle. No device or network."""
from pathlib import Path
import tempfile
import shutil
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'tools'))
from check_fonts import audit


class FontReleaseTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)/'Example.app'
        self.web = self.root/'Assets/Web'
        self.licenses = self.root/'Assets/Licenses'
        original = ROOT/'物理板书.swiftpm/Assets'
        shutil.copytree(original/'Web', self.web)
        shutil.copytree(original/'Licenses', self.licenses)
        self.ttf = self.web/'LibreBaskerville-Italic.ttf'

    def test_original_files(self):
        self.assertEqual(audit(self.root), (39, 22))

    def test_unlisted_copy_outside_assets(self):
        shutil.copyfile(self.ttf, self.root/'AppFont.ttf')
        with self.assertRaisesRegex(ValueError, '未复核'):
            audit(self.root)

    def test_disguised_regular_face(self):
        shutil.copyfile(self.ttf, self.web/'cache.bin')
        with self.assertRaisesRegex(ValueError, '未复核'):
            audit(self.root)

    def test_disguised_math_face(self):
        shutil.copyfile(self.web/'fonts/KaTeX_Main-Regular.woff2', self.root/'math.bin')
        with self.assertRaisesRegex(ValueError, '未复核'):
            audit(self.root)

    def test_new_bytes_same_name(self):
        shutil.copyfile(self.web/'Allura-Regular.ttf', self.ttf)
        with self.assertRaisesRegex(ValueError, '内容不符'):
            audit(self.root)

    def test_unlicensed_copy_of_preview_only_font(self):
        (self.licenses/'ARPHICPL.TXT').unlink()
        with self.assertRaisesRegex(ValueError, '缺少资源'):
            audit(self.root)

    def test_modified_woff2(self):
        target = self.web/'LingfeiQingkai-Regular.woff2'
        target.write_bytes(target.read_bytes()[:-1])
        with self.assertRaisesRegex(ValueError, '内容不符'):
            audit(self.root)

    def test_missing_notice(self):
        (self.licenses/'KaTeX-Fonts-OFL.txt').unlink()
        with self.assertRaisesRegex(ValueError, '缺少资源'):
            audit(self.root)

    def test_damaged_notice(self):
        (self.licenses/'LibreBaskerville-OFL.txt').write_text('Missing terms')
        with self.assertRaisesRegex(ValueError, '内容不符'):
            audit(self.root)

    def test_symlink(self):
        (self.root/'hidden').symlink_to(self.ttf)
        with self.assertRaisesRegex(ValueError, '符号链接'):
            audit(self.root)


if __name__=='__main__':
    unittest.main()
