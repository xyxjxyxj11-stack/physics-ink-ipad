"""Offline release check. Inspect both project files and the actual .app bundle.

The inventory records a manual review of individual upstream files and notices.
A checksum is not a license. A new font or a changed notice requires review.
"""
from pathlib import Path
import hashlib
import json
import sys

BASE = Path(__file__).resolve().parents[1]
INVENTORY = BASE / 'tools/font_inventory.json'
SUFFIXES = {'.font', '.dfont', '.ttc', '.ttf', '.otc', '.otf', '.woff', '.woff2', '.pfa', '.pfb', '.eot'}
MAGIC = {b'ttcf', b'wOFF', b'wOF2', b'OTTO', b'true', b'typ1'}


def font_file(file):
    if file.suffix.lower() in SUFFIXES:
        return True
    with file.open('rb') as handle:
        prefix = handle.read(12)
        if prefix[:4] in MAGIC:
            return True
        if prefix[:4] != b'\0\1\0\0' or len(prefix) < 12:
            return False
        count = int.from_bytes(prefix[4:6], 'big')
        if not 0 < count <= 256:
            return False
        directory = handle.read(count * 16)
        tags = {directory[pos:pos+4] for pos in range(0, len(directory), 16)}
        return {b'head', b'name'} <= tags


def audit(root):
    library = json.loads(INVENTORY.read_text(encoding='utf-8'))
    fonts, notices = library['fonts'], library['notices']
    if (library['schema'], len(fonts), len(notices)) != (2, 39, 22):
        raise ValueError('字体清单版本或数量不符')
    declared = {item['license'] for item in fonts.values()}
    declared.update(term for item in fonts.values() for term in item.get('also', []))
    if declared != set(notices) - {'KaTeX-LICENSE.txt'}:
        raise ValueError('字体原始许可未逐项对应')
    required = {'Assets/'+name: meta for name, meta in fonts.items()}
    required.update({'Assets/Licenses/'+name: meta for name, meta in notices.items()})
    found = set()
    for file in root.rglob('*'):
        if file.is_symlink():
            raise ValueError('打包内容中有符号链接 '+file.name)
        if not file.is_file():
            continue
        key = file.relative_to(root).as_posix()
        if key not in required:
            if key.startswith('Assets/Licenses/') or font_file(file):
                raise ValueError('出现未复核的字体或许可 '+key)
            continue
        digest = hashlib.sha256(file.read_bytes()).hexdigest()
        if digest != required[key]['sha256']:
            raise ValueError('原始文件内容不符 '+key)
        found.add(key)
    missing = set(required) - found
    if missing:
        raise ValueError('缺少资源 '+', '.join(sorted(missing)))
    return len(fonts), len(notices)


if __name__ == '__main__':
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else BASE / '物理板书.swiftpm'
    try:
        count, terms = audit(target)
        print(f'{target.name} 已核验 {count} 份字体和 {terms} 份许可文件')
    except (ValueError, KeyError, OSError) as exc:
        raise SystemExit('字体审核失败，已终止构建。'+str(exc))
