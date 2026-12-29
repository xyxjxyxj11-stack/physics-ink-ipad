"""Create local CJK + English glyph sources for grid-letters.swift. No user pages."""
from pathlib import Path
import json
import subprocess
from reportlab.pdfgen import canvas
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfbase import pdfmetrics

root = Path(__file__).resolve().parents[1]
out = root / 'tmp/grid-letters'
out.mkdir(exist_ok=True, parents=True)
supplemental = Path('/System/Library/Fonts/Supplemental')


def optional(name):
    glob = f'com_apple_MobileAsset_Font*/*.asset/AssetData/{name}'
    return next(Path('/System/Library/AssetsV2').glob(glob), None)


catalog = [
    ('Hei', Path('/System/Library/Fonts/STHeiti Light.ttc'), 1, 'chinese'),
    ('Kai', optional('Kaiti.ttc'), 0, 'chinese'),
    ('Xing', optional('Xingkai.ttc'), 2, 'chinese'),
    ('Zhi', root / '物理板书.swiftpm/Assets/Web/ZhiMangXing-Regular.ttf', 0, 'chinese'),
    ('BaskItalic', supplemental / 'Baskerville.ttc', 2, 'english'),
    ('Arial', supplemental / 'Arial.ttf', 0, 'english'),
    ('Chalkboard', supplemental / 'Chalkboard.ttc', 0, 'english'),
    ('BradleyHand', supplemental / 'Bradley Hand Bold.ttf', 0, 'english'),
]
alphabet = {'chinese': '物理加速度动量守恒', 'english': 'InitialvelocityWaveHeatmassforceenergysoundwaveF=maVIRmghsincosxtalog2ImpulseCurrentKineticlightPowerFieldvoltagelengthdensity'}
pdf = out / 'glyphs.pdf'
doc = canvas.Canvas(str(pdf), pagesize=(160, 160), invariant=True)
faces = []
count = 0
for name, path, index, language in catalog:
    if not path or not path.is_file():
        continue
    chars = ''.join(dict.fromkeys(alphabet[language]))
    font = TTFont(name, str(path), subfontIndex=index)
    if not all(ord(ch) in font.face.charWidths for ch in chars):
        continue
    pdfmetrics.registerFont(font)
    for ch in chars:
        doc.setFont(name, 96)
        doc.setFillColorRGB(.05, .10, .18)
        doc.drawCentredString(80, 44, ch)
        doc.showPage()
        count += 1
    faces.append(dict(name=name, text=chars, language=language))
doc.save()
assert {f['language'] for f in faces} == set(alphabet)
subprocess.run(['pdftoppm', '-png', '-r', '72', str(pdf), str(out / 'glyph')], check=True)
(out / 'characters.json').write_text(json.dumps({'faces': faces, 'digits': len(str(count))}, ensure_ascii=False))
print('Generated', count, 'glyphs in', [f['name'] for f in faces])
