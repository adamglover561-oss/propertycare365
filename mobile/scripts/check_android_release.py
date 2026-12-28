import sys, zipfile, json, hashlib, re, pathlib
from collections import defaultdict
if not __debug__:
 raise RuntimeError('Release validation requires Python assertions')
def decode(data):
 d=defaultdict(list);it=iter(data)
 def var(i):
  v=i&127;shift=7
  while i>=128:
   i=next(it);v|=(i&127)<<shift;shift+=7
  return v
 for b in it:
  k=var(b); wire=k&7
  if wire==0:x=var(next(it))
  else:
   n={1:8,5:4}.get(wire) if wire!=2 else var(next(it))
   assert n is not None
   x=bytes(next(it) for _ in range(n))
  d[k>>3].append(x)
 return d
def node(dat):
 e=decode(decode(dat)[1][0]);attrs={}
 for attrib in e[4]:
  a=decode(attrib);v=a[3][0].decode() if a[3] else None
  if not v and a[6]:
   p=decode(a[6][0])
   if p[7]:
    p=decode(p[7][0]);v=str(next(iter(p.values()))[0]) if p else '0'
  attrs[a[2][0].decode()]=v
 return e[3][0].decode(),attrs,[node(child) for child in e[5] if decode(child)[1]]
f=pathlib.Path(sys.argv[1]); print(f.name,hashlib.sha256(f.read_bytes()).hexdigest())
with zipfile.ZipFile(f) as z:
 ns=z.namelist()
 assert z.testzip()==None and len(set(ns))==len(ns)
 assert not any(re.search(r'\.(jks|keystore|p12|pem|pfx|env|map)$',n,re.I) for n in ns)
 native_libs=[n for n in ns if n.endswith('.so')]
 print('Packaged native libraries:',len(native_libs))
 for n in native_libs:
  # Play's 16 KiB page-size requirement applies to 64-bit native code.
  if not any('/lib/'+abi+'/' in n for abi in ('arm64-v8a','x86_64')):continue
  import subprocess,tempfile
  with tempfile.NamedTemporaryFile(suffix='.so') as lib:
   lib.write(z.read(n));lib.flush()
   headers=subprocess.check_output(['readelf','-lW',lib.name],text=True)
  loads=[line.split() for line in headers.splitlines() if line.strip().startswith('LOAD ')]
  assert loads and all(int(seg[-1],0)>=16384 for seg in loads),n
 cfg=json.loads(z.read('base/assets/capacitor.config.json'))
 assert cfg['appId']==sys.argv[2] and not cfg.get('server',{}).get('cleartext')
 root,attrs,kids=node(z.read('base/manifest/AndroidManifest.xml'))
 assert root=='manifest' and attrs['package']==sys.argv[2]
 print(attrs)
 for name,a,k in kids:
  if name=='uses-sdk':
   print(a);assert int(a['targetSdkVersion'])>=36
  if name=='application':
   print('security flags', {p:a.get(p,'default') for p in ['debuggable','testOnly','usesCleartextTraffic','allowBackup']})
   assert all(a.get(p,'0') in ('0','false') for p in ['debuggable','testOnly','usesCleartextTraffic'])
  if name=='uses-permission':print(a['name'])
 apps=[a for name,a,k in kids if name=='application']
 assert len([name for name,a,k in kids if name=='uses-sdk'])==1
 assert len(apps)==1
 assert apps[0].get('allowBackup') in ('false','0')
 assert apps[0].get('fullBackupContent') in ('false','0')
 assert apps[0].get('usesCleartextTraffic') in ('false','0')
 assert 'dataExtractionRules' in apps[0]
 assert any(n.endswith('/pc360_data_extraction_rules.xml') for n in ns)
 assert attrs['versionCode']=='3' and attrs['versionName']=='1.0.1'
 assert not any(name=='uses-permission' and a.get('name','').endswith(('SCHEDULE_EXACT_ALARM','USE_EXACT_ALARM')) for name,a,k in kids)
 assert not any(n.upper().startswith('META-INF/') and n.upper().endswith(('.SF','.RSA','.DSA','.EC')) for n in ns), 'Expected unsigned bundle'
 print('AAB structure OK:',len(ns),'files')
