"""KaTeX program (MIT) and original WOFF2 (SIL OFL 1.1). No install scripts.
Retain the SFNT notices and license in Assets/Licenses/KaTeX-Fonts-OFL.txt.
Run tools/check_fonts.py and tests/font-audit.cjs before releasing a new revision.
"""
from pathlib import Path
import hashlib,base64,io,tarfile,subprocess
root=Path(__file__).resolve().parents[1]/'物理板书.swiftpm/Assets'
data=subprocess.check_output(['curl','-fsSL','--retry','3','--max-time','80','https://registry.npmjs.org/katex/-/katex-0.19.4.tgz'])
assert base64.b64encode(hashlib.sha512(data).digest()).decode()=='A6BFAST8DIJsneMOcyX59AYfUi7CMul1Mr37YVBLGtXNaSvhY0LBLZPffzlrLtWz2eAtV2DYrR6RkK1rvq2aXw=='
with tarfile.open(fileobj=io.BytesIO(data),mode='r:gz') as t:
 for x in t:
  if not x.isfile():continue
  name=x.name.removeprefix('package/')
  if name in ('dist/katex.min.css','dist/katex.min.js') or (name.startswith('dist/fonts/KaTeX_') and name.endswith('.woff2')):
   dest=root/'Web'/name.removeprefix('dist/')
  elif 'license' in name.lower():dest=root/'Licenses'/('KaTeX-'+name.replace('/','-')+'.txt')
  else: continue
  assert '..' not in name
  dest.parent.mkdir(parents=True,exist_ok=True)
  dest.write_bytes(t.extractfile(x).read())
print('KaTeX WOFF2',len(list((root/'Web/fonts').glob('*.woff2'))))
