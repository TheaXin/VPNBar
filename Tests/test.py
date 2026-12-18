from http.server import HTTPServer,BaseHTTPRequestHandler
import os,subprocess,tempfile,threading,pathlib
root=pathlib.Path(__file__).resolve().parent.parent
cases=[(429,None,'limit'),(500,None,'network'),
(200,'upload=5; download=20; total=500; expire=1800000000','25/500'),
(200,'upload=5; download=20; total=500; expire=','25/500'),
(200,'upload=0; download=25; total=500','25/500'),
(200,'total=500;Download=20;UPLOAD=5; extra=foo','25/500'),
(200,'upload=0;download=25;total=0','unlimited'),
(200,'upload=1;total=20','incomplete'),
(200,None,'missing'),
(200,'upload=1;upload=2;download=2;total=3','invalid'),
(200,'upload=-1;download=2;total=3','invalid'),
(200,'upload=18446744073709551615;download=1;total=10','invalid'),
(200,'upload=10;download=20;total=25','30/25'),
(302,None,'redirect'),(403,None,'denied'),(444,None,'denied')]
class Test(BaseHTTPRequestHandler):
 def do_GET(self):
  code,header,_=cases[int(self.path[1:])]
  self.send_response(code)
  if header:self.send_header('subscription-userinfo',header)
  if code==302:self.send_header('Location','/0')
  self.end_headers()
 def log_message(self,*args):pass
with tempfile.TemporaryDirectory() as d,HTTPServer(('127.0.0.1',0),Test) as s:
 threading.Thread(target=s.serve_forever,daemon=True).start()
 src=pathlib.Path(d)/'main.swift'
 src.write_text((root/'Subscription.swift').read_text()+'\n'+(root/'Tests/fixture.swift').read_text())
 flags=['-vfsoverlay',os.environ['SWIFT_OVERLAY']] if os.getenv('SWIFT_OVERLAY') else []
 subprocess.run(['swiftc',*flags,str(src),'-o',d+'/probe'],check=True)
 out=subprocess.check_output([d+'/probe',str(s.server_port),str(len(cases))],text=True).splitlines()
 assert out==[c[2] for c in cases],out
 print(len(out),'passed',out)
