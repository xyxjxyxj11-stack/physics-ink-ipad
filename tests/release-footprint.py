"""Check a built iPad Release app against the source tree, without installing it.

Run after a local Xcode build. A comparison limit is optional and has no effect
on signing or updates. Counts regular file lengths, not filesystem allocation,
the compressed download or user-created notebooks.
"""
import argparse
from collections import Counter
from pathlib import Path
import plistlib
import sys

PROJECT = Path(__file__).resolve().parents[1]
DEFAULT = PROJECT / 'tmp/derived/Build/Products/Release-iphoneos/PhysicsInk.app'
MIB = 1 << 20


def inventory(root):
    if root.is_symlink() or not root.is_dir():
        raise ValueError('未找到实体目录 ' + str(root))
    sizes = {}
    for item in root.rglob('*'):
        if item.is_symlink() or item.suffix == '.dSYM':
            raise ValueError('意外的链接或调试文件 ' + item.name)
        if item.is_file():
            sizes[item.relative_to(root)] = item.stat().st_size
    return sizes


def identical(a, b):
    with a.open('rb') as left, b.open('rb') as right:
        while True:
            block = left.read(MIB)
            if block != right.read(MIB):
                return False
            if not block:
                return True


def run(bundle, limit):
    files = inventory(bundle)
    with (bundle / 'Info.plist').open('rb') as data:
        info = plistlib.load(data)
    exe = Path(info['CFBundleExecutable'])
    if not files.get(exe) or info['CFBundleIdentifier'] != 'com.lzy.PhysicsInk.Pad':
        raise ValueError('请指定书圣模拟器的 iPad 发布构建')
    expected = inventory(PROJECT / '物理板书.swiftpm/Assets')
    bundled = inventory(bundle / 'Assets')
    for name in sorted(expected.keys() | bundled.keys()):
        if expected.get(name) != bundled.get(name) or not identical(
                PROJECT / '物理板书.swiftpm/Assets' / name, bundle / 'Assets' / name):
            raise ValueError('打包资源与源文件不一致 ' + str(name))
    groups = Counter()
    for name, size in files.items():
        if name == exe:
            group = '可执行文件'
        elif name.parts[0] == 'Assets':
            group = {'Text': '文字识别', 'Math': '公式识别', 'Web': '排版与字体',
                     'TypeSamples': '中文字样'}.get(name.parts[1], '其他资源')
            if name.name.startswith('FormulaPlates.'):
                group = '插入公式'
        else:
            group = '签名、图标及其他'
        groups[group] += size
    total = sum(files.values())
    print('构建', info['CFBundleVersion'], '逐字节核对', len(expected), '个资源文件')
    for name, size in groups.most_common():
        print(f'{name} {size:,} B ({size / MIB:.3f} MiB)')
    print(f'合计 {total:,} B ({total / MIB:.3f} MiB)')
    if limit is not None and total > limit * MIB:
        raise ValueError(f'超过本次对照值 {limit} MiB，请检查新增体积')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('bundle', type=Path, nargs='?', default=DEFAULT)
    parser.add_argument('--max-mib', type=int, help='Optional comparison for this run')
    options = parser.parse_args()
    try:
        run(options.bundle, options.max_mib)
    except (KeyError, OSError, ValueError, plistlib.InvalidFileException) as e:
        sys.exit(str(e))
