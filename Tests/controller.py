"""Exercise the compiled monitor against a local, synthetic controller."""
import pathlib, subprocess, threading
from http.server import BaseHTTPRequestHandler, HTTPServer

binary=pathlib.Path(__file__).resolve().parents[1]/'build/activity-test'
class Stub(BaseHTTPRequestHandler):
    code=200
    hits=[]
    def do_GET(self):
        self.hits.append(self.path)
        self.send_response(self.code)
        if self.code==302:self.send_header('Location','/unexpected')
        self.end_headers()
        if self.code==200:self.wfile.write(b'{"connections":null}')
    def log_message(self,*args):pass

with HTTPServer(('127.0.0.1',0),Stub) as server:
    threading.Thread(target=server.serve_forever,daemon=True).start()
    for code,status in [(200,0),(401,1),(403,1),(302,1),(500,1),(200,0)]:
        Stub.code=code
        p=subprocess.run([binary,str(server.server_port)],capture_output=True,timeout=10)
        assert p.returncode==status,(code,p.returncode,p.stderr[:200])
    assert Stub.hits==['/connections']*6,Stub.hits
    print('Controller responses and redirect rejection OK')
