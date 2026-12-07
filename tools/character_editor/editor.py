from pathlib import Path
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
import re,json,base64,webbrowser,shutil,time,os
ROOT=Path(__file__).resolve().parents[2]; HERE=Path(__file__).parent
PROPS={'idle_animation':'layer_idle','Run_animation':'layer_run','raihatgiong':'layer_raihat','show_item':'layer_showitem','use_tool_animation':'layer_use_hoe','use_sickle_animation':'layer_use_sickle','use_swing_animation':'layer_use_swing','use_water_animation':'layer_use_water'}
def metadata():
 s=(ROOT/'scn/Player/Player.tscn').read_text(encoding='utf-8'); ext={i:p for p,i in re.findall(r'\[ext_resource type="Texture2D"[^\n]*path="res://([^"]+)" id="([^"]+)"',s)}; atlas={}
 for i,a,x,y,w,h in re.findall(r'\[sub_resource type="AtlasTexture" id="([^"]+)"\]\s+atlas = ExtResource\("([^"]+)"\)\s+region = Rect2\((\d+), (\d+), (\d+), (\d+)\)',s): atlas[i]={'path':ext[a],'rect':list(map(int,(x,y,w,h)))}
 out={}
 for frames,loop,name,speed in re.findall(r'"frames": \[(.*?)\],\s*"loop": (true|false),\s*"name": &"([^"]+)",\s*"speed": ([\d.]+)',s,re.S):
  fs=[]
  for dur,kind,i in re.findall(r'"duration": ([\d.]+),\s*"texture": (SubResource|ExtResource)\("([^"]+)"\)',frames):
   f=dict(atlas[i]) if kind=='SubResource' else {'path':ext[i],'rect':None};f['duration']=float(dur);fs.append(f)
  if fs:out[name]={'frames':fs,'loop':loop=='true','speed':float(speed)}
 return out
META=metadata(); PATHS={f['path'] for a in META.values() for f in a['frames']}
def png(s):
 b=base64.b64decode(s.split(',',1)[1],validate=True)
 if not b.startswith(b'\x89PNG\r\n\x1a\n') or len(b)>10_000_000:raise ValueError('Invalid PNG')
 return b
def export(d):
 ident=d['id']; name=d['name'];
 if not re.fullmatch(r'[A-Za-z0-9_]{1,64}',ident) or not name.strip():raise ValueError('Invalid ID/name')
 dest=ROOT/'Assest/Items/costume/CharacterEditor'/ident; item=ROOT/'scripts/Items/Costume/CharacterEditor'/f'{ident}.tres'
 for f in (ROOT/'scripts/Items').rglob('*.tres'):
  if f!=item and re.search(r'^id\s*=\s*"'+re.escape(ident)+r'"',f.read_text(encoding='utf-8'),re.M):raise ValueError('Item ID already exists: '+str(f))
 sheets=d['sheets']; expected={Path(p).stem for p in PATHS};
 if set(sheets)!=expected or not expected<=set(PROPS):raise ValueError('Missing or unknown sheets')
 files={k+'.png':png(v) for k,v in sheets.items()};files['icon.png']=png(d['icon']);files['editor.json']=json.dumps(d['project'],ensure_ascii=False,indent=2).encode()
 lines=['[gd_resource type="Resource" script_class="ItemData" format=3]','', '[ext_resource type="Script" path="res://scripts/ItemData.gd" id="1_script"]']; rel=dest.relative_to(ROOT).as_posix(); lines.append(f'[ext_resource type="Texture2D" path="res://{rel}/icon.png" id="2_icon"]'); props=[]
 for i,k in enumerate(sorted(sheets),3):
  lines.append(f'[ext_resource type="Texture2D" path="res://{rel}/{k}.png" id="{i}_tex"]');props.append(f'{PROPS[k]} = ExtResource("{i}_tex")')
 lines+=['','[resource]','script = ExtResource("1_script")','id = '+json.dumps(ident),'name = '+json.dumps(name,ensure_ascii=False),'icon = ExtResource("2_icon")','max_stack = 1','price = 1','type = 1','equip_slot = 1']+props
 if dest.exists() or item.exists():
  backup=ROOT/'tools/character_editor/backups'/f'{ident}_{time.time_ns()}';backup.mkdir(parents=True)
  if dest.exists():shutil.copytree(dest,backup/'assets')
  if item.exists():shutil.copy2(item,backup/'item.tres')
 dest.mkdir(parents=True,exist_ok=True);item.parent.mkdir(parents=True,exist_ok=True)
 for n,b in files.items():(dest/n).write_bytes(b)
 item.write_text('\n'.join(lines)+'\n',encoding='utf-8');return str(item.relative_to(ROOT))
class Handler(BaseHTTPRequestHandler):
 def send(self,b,typ='application/json',status=200):
  self.send_response(status);self.send_header('Content-Type',typ);self.send_header('Content-Length',str(len(b)));self.end_headers();self.wfile.write(b)
 def do_GET(self):
  from urllib.parse import urlparse,parse_qs
  u=urlparse(self.path)
  if u.path=='/':self.send((HERE/'index.html').read_bytes(),'text/html; charset=utf-8')
  elif u.path=='/meta':self.send(json.dumps(META).encode())
  elif u.path=='/asset':
   p=parse_qs(u.query).get('p',[''])[0]
   if p in PATHS:self.send((ROOT/p).read_bytes(),'image/png')
   else:self.send(b'{}',status=404)
  else:self.send(b'{}',status=404)
 def do_POST(self):
  try:
   if self.path!='/export' or self.headers.get('Origin')!=f'http://127.0.0.1:{self.server.server_port}':raise ValueError('Invalid request origin')
   n=int(self.headers['Content-Length']);
   if not 0<n<50_000_000:raise ValueError('Invalid size')
   result=export(json.loads(self.rfile.read(n)));self.send(json.dumps({'path':result}).encode())
  except Exception as e:self.send(json.dumps({'error':str(e)}).encode(),status=400)
if __name__=='__main__':
 server=ThreadingHTTPServer(('127.0.0.1',0),Handler);url=f'http://127.0.0.1:{server.server_port}';print('HVM Character Editor:',url,flush=True);webbrowser.open(url);server.serve_forever()
