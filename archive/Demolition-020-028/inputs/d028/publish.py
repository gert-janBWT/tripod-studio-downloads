"""One-time, explicitly approved d.1.028 release. No other release/feed is writable here."""
from pathlib import Path
import base64, hashlib, json, os, shutil, subprocess, time, urllib.request, urllib.error
ROOT=Path(__file__).resolve().parent
REPO='gert-janBWT/tripod-studio-downloads'; TAG='demolition-demolition-0.1.28'
FEED='feeds/demolition-demolition-preview-v2.json'; API='https://api.github.com/repos/'+REPO
INVENTORY='App/resources/app/update-installation.json'
def sha(p):
 with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def api(route,method='GET',body=None):
 data=json.dumps(body).encode() if body is not None else None
 request=urllib.request.Request(API+route,data=data,method=method,headers={'Authorization':'Bearer '+os.environ['GH_TOKEN'],'Accept':'application/vnd.github+json','Content-Type':'application/json','X-GitHub-Api-Version':'2022-11-28'})
 with urllib.request.urlopen(request,timeout=120) as r:return json.load(r)
def download(url,target):
 with urllib.request.urlopen(urllib.request.Request(url,headers={'User-Agent':'Demolition-release-verification'}),timeout=180) as src,target.open('wb') as dest:shutil.copyfileobj(src,dest)
def extract(file,target):subprocess.run(['7z','x','-y',str(file),'-o'+str(target)],check=True,stdout=subprocess.DEVNULL)
def verify(root,manifest):
 for entry in manifest['files']:
  p=root/entry['path'];assert p.is_file() and p.stat().st_size==entry['size'] and sha(p)==entry['sha256'],entry['path']
def main():
 assert os.environ.get('GITHUB_REPOSITORY')==REPO
 current=api('/contents/'+FEED);original=json.loads(base64.b64decode(current['content']))
 assert original['product']=='demolition'
 previous=original['release']
 baselines={'0.1.24','0.1.25','0.1.26','0.1.27'}
 assert previous['version'] in baselines,'Feed advanced; stop instead of overwriting'
 base_version=previous['version']
 feed=json.loads((ROOT/'feed-template.json').read_text())
 assert {p['baseVersion'] for p in feed['release']['patches']}==baselines
 patch_assets={}
 for p in feed['release']['patches']:
  version=p['baseVersion'];artifact=ROOT/(TAG+'-from-'+version+'-patch-win-x64.exe')
  assert sha(artifact)==p['sha256'] and artifact.stat().st_size==p['size']
  patch_assets[version]=artifact
 try:api('/releases/tags/'+TAG)
 except urllib.error.HTTPError as e:
  if e.code!=404:raise
 else:raise RuntimeError('d.1.028 release already exists; inspect before retrying')
 before={x['path']:x['sha'] for x in api('/contents/feeds') if x['type']=='file' and x['path']!=FEED}
 work=Path(os.environ['RUNNER_TEMP'])/'demolition028';work.mkdir();base=work/'baseline.exe';payload=work/'payload';baseline=work/'baseline';patchdir=work/'patch-extracted'
 patch=patch_assets[base_version]
 download('https://github.com/'+REPO+'/releases/download/demolition-demolition-'+base_version+'/demolition-demolition-'+base_version+'-win-x64.exe',base);assert sha(base)==previous['sha256']
 extract(base,baseline);old=json.loads((baseline/INVENTORY).read_text());verify(baseline,old)
 payload.mkdir()
 for entry in old['files']+[{'path':INVENTORY}]:
  p=payload/entry['path'];p.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(baseline/entry['path'],p)
 extract(patch,patchdir);pdata=patchdir/'$PLUGINSDIR/patch';plan=json.loads((pdata/'plan.json').read_text());chunks=(pdata/'chunks.bin').read_bytes()
 assert plan['product']==plan['edition']=='demolition' and plan['baseVersion']==base_version and plan['version']=='0.1.28'
 assert sha(payload/INVENTORY)==plan['baseManifestSHA256']
 for change in plan['changes']:
  p=payload/change['path'];assert p.resolve().is_relative_to(payload.resolve());olddata=p.read_bytes() if p.exists() else b'';data=b''.join((olddata[op['copy']:op['copy']+op['length']] if 'copy' in op else chunks[op['data']:op['data']+op['length']]) for op in change['operations']);assert len(data)==change['size'] and hashlib.sha256(data).hexdigest()==change['sha256'];p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(data)
 for name in plan['remove']:
  p=payload/name;assert p.resolve().is_relative_to(payload.resolve());p.unlink()
 target=json.loads((payload/INVENTORY).read_text());assert target['version']=='0.1.28';verify(payload,target)
 assert len(target['files'])==110 and sha(payload/INVENTORY)=='9a09b5a6e3dfd8bcf197c60998530abc5bca4f2a0f02fb604b394db7c6db1eb8'
 installer=work/(TAG+'-win-x64.exe');deletes=work/'uninstall.nsh';lines=[]
 for p in sorted(payload.rglob('*')):
  if p.is_file():lines.append('Delete "$INSTDIR\\'+str(p.relative_to(payload)).replace('/','\\').replace('$','$$')+'"')
 for p in sorted((p for p in payload.rglob('*') if p.is_dir()),key=lambda p:len(p.parts),reverse=True):lines.append('RMDir "$INSTDIR\\'+str(p.relative_to(payload)).replace('/','\\').replace('$','$$')+'"')
 deletes.write_text('\n'.join(lines)+'\n')
 shutil.copyfile(payload/'App/resources/app/explosion.ico',ROOT/'explosion.ico')
 subprocess.run(['makensis','-V2','-DPAYLOAD='+str(payload),'-DOUTPUT='+str(installer),'-DUNINSTALL_FILES='+str(deletes),str(ROOT/'installer.nsi')],check=True)
 check=work/'verify-full';extract(installer,check);verify(check,target);assert (check/INVENTORY).read_bytes()==(payload/INVENTORY).read_bytes()
 import pefile
 pe=pefile.PE(str(installer));strings={k:v for entries in pe.FileInfo for info in entries if hasattr(info,'StringTable') for t in info.StringTable for k,v in t.entries.items()};assert strings[b'ProductName']==b'Tripod Studio Demolition' and strings[b'ProductVersion']==b'd.1.028' and strings[b'FileVersion']==b'0.1.28.0' and strings[b'FileDescription']==b'Tripod Studio Demolition d.1.028 Setup';pe.close()
 feed['release']['size']=installer.stat().st_size;feed['release']['sha256']=sha(installer)
 rel=api('/releases','POST',{'tag_name':TAG,'target_commitish':os.environ['GITHUB_SHA'],'name':'BWT Studios Demolition d.1.028','body':feed['release']['notes'],'draft':True,'prerelease':True})
 for p in [*patch_assets.values(),installer]:
  url=rel['upload_url'].split('{')[0]+'?name='+p.name
  req=urllib.request.Request(url,data=p.read_bytes(),method='POST',headers={'Authorization':'Bearer '+os.environ['GH_TOKEN'],'Content-Type':'application/octet-stream'})
  with urllib.request.urlopen(req,timeout=300) as r:asset=json.load(r)
  assert asset['size']==p.stat().st_size
 api('/releases/'+str(rel['id']),'PATCH',{'draft':False,'prerelease':True,'make_latest':'false'})
 for p in [*patch_assets.values(),installer]:
  verified=work/('public-'+p.name)
  for attempt in range(6):
   try:download('https://github.com/'+REPO+'/releases/download/'+TAG+'/'+p.name,verified);assert sha(verified)==sha(p);break
   except (urllib.error.HTTPError,AssertionError):
    if attempt==5:raise
    time.sleep(5)
 # Only now advertise the update; optimistic SHA prevents overwriting concurrent edits.
 assert api('/contents/'+FEED)['sha']==current['sha']
 api('/contents/'+FEED,'PUT',{'message':'Publish verified Demolition d.1.028 in-app update','sha':current['sha'],'content':base64.b64encode((json.dumps(feed,indent=2)+'\n').encode()).decode(),'branch':'main'})
 after={x['path']:x['sha'] for x in api('/contents/feeds') if x['type']=='file' and x['path']!=FEED};assert before==after,'Unexpected other-feed change'
 assert json.loads(base64.b64decode(api('/contents/'+FEED)['content']))==feed
 print(json.dumps({'published':TAG,'patchBytes':patch.stat().st_size,'fullSHA256':sha(installer),'fullBytes':installer.stat().st_size,'allTargetFilesVerified':110,'otherFeedsUnchanged':True}))
if __name__=='__main__':main()
