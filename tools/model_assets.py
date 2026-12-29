"""Fetch only public model data pinned to the tested commits. No pip/install, executed at build preparation only."""
import concurrent.futures, json, hashlib, subprocess, tempfile
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
ASSETS=BASE/'物理板书.swiftpm/Assets'
files=[
 ('bitsbyteslab/PP-FormulaNet_plus-S-CoreML','89fe0fbe7554a193e6e6da711bd3774a2a400b08','Math',('pp_formulanet_plus_s_enc.mlmodelc/', 'pp_formulanet_plus_s_dec.mlmodelc/', 'embedding_q8.bin', 'vocab_pieces.json')),
 ('QuincySx/pp-ocrv6-small-coreml','148f5c4faa781aea33d012225c57a3fa3bfd284a','Text',('fp16/PPOCRv6Rec.mlmodelc/', 'characters.json','LICENSE-PaddleOCR.txt','NOTICE.txt'))]
def read(url):
 return subprocess.check_output(['curl','--fail','--silent','--show-error','--location','--max-time','155','--retry','3','--retry-delay','1',url],stderr=subprocess.DEVNULL)
def fetch(job):
 url,loc,s=job
 def ok(data):
  if len(data)!=s['size']:return False
  if s.get('lfs'):return hashlib.sha256(data).hexdigest()==s['lfs']['sha256']
  return hashlib.sha1(b'blob '+str(len(data)).encode()+b'\0'+data).hexdigest()==s['blobId']
 if loc.exists() and ok(loc.read_bytes()):return
 loc.parent.mkdir(exist_ok=True,parents=True)
 for u in (url,url+'?download=true'):
  try:
   data=read(u)
   if ok(data):
    loc.write_bytes(data);print('ok',loc.relative_to(ASSETS),len(data),flush=True);return
  except subprocess.CalledProcessError:pass
 raise RuntimeError('model data could not be verified: '+str(loc))
if __name__=='__main__':
 jobs=[]
 for repo,rev,path,allow in files:
  cache=BASE/'tmp/work'/('eq.json' if path=='Math' else 'txt.json')
  data=json.loads(cache.read_bytes() if cache.is_file() else read('https://huggingface.co/api/models/'+repo+'/revision/'+rev+'?blobs=true'))
  assert data['sha']==rev
  for f in data['siblings']:
   name=f['rfilename']
   if not name.startswith(allow) or '..' in name or name.startswith('/'):continue
   jobs.append(('https://huggingface.co/'+repo+'/resolve/'+rev+'/'+name,ASSETS/path/name.removeprefix('fp16/'),f))
 with concurrent.futures.ThreadPoolExecutor(5) as pool:list(pool.map(fetch,jobs))
 print('Verified',len(jobs),'files',sum(s['size'] for _,_,s in jobs),'bytes')
