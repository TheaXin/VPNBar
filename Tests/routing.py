import os, pathlib,json,subprocess,threading,urllib.parse
from http.server import BaseHTTPRequestHandler, HTTPServer
root=pathlib.Path(__file__).resolve().parents[1]
flags=['-vfsoverlay',os.environ['SWIFT_OVERLAY']] if os.getenv('SWIFT_OVERLAY') else []
(root/'build').mkdir(exist_ok=True)
subprocess.run(['swiftc',*flags,'Activity.swift','Policy.swift','Tests/Routing/main.swift','-o','build/policy-test'],check=True,cwd=root)
choices=['P','DIRECT','REJECT','B']
group='普通 / Web'
nodes={k:dict(type='Selector',all=choices,now='P') for k in [group,'GLOBAL','OpenAI','Claude']}
nodes.update(P=dict(type='Shadowsocks'),B=dict(type='VMess'),DIRECT=dict(type='Direct'),REJECT=dict(type='Reject'))
writes=[]
class API(BaseHTTPRequestHandler):
 def do_GET(self):
  if self.path=='/version':data={'version':'test'}
  elif self.path=='/connections':data={'connections':[]}
  elif self.path=='/configs':data={'mode':'rule'}
  elif self.path=='/proxies':data={'proxies':nodes}
  else:self.send_error(404);return
  self.send_response(200);self.end_headers();self.wfile.write(json.dumps(data).encode())
 def do_PUT(self):
  assert urllib.parse.unquote(self.path)=='/proxies/'+group
  assert self.headers['Authorization']=='Bearer fixture'
  value=json.loads(self.rfile.read(int(self.headers['Content-Length'])))['name']
  writes.append(value);nodes[group]['now']=value
  self.send_response(204);self.end_headers()
 def log_message(self,*args):pass
with HTTPServer(('127.0.0.1',0),API) as server:
 threading.Thread(target=server.serve_forever,daemon=True).start()
 subprocess.run([root/'build/policy-test',str(server.server_port)],check=True,timeout=30)
 assert writes==['DIRECT','B','P','DIRECT'],writes
