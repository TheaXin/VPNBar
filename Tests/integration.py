import pathlib,tempfile,subprocess,os,uuid,threading
from http.server import HTTPServer,BaseHTTPRequestHandler
root=pathlib.Path(__file__).resolve().parent.parent
class Handler(BaseHTTPRequestHandler):
 def do_GET(self):
  self.send_response(200)
  self.send_header('Subscription-Userinfo','upload=1073741824; download=2147483648; total=10737418240')
  self.end_headers()
 def log_message(self,*args):pass
with tempfile.TemporaryDirectory() as d,HTTPServer(('127.0.0.1',0),Handler) as server:
 threading.Thread(target=server.serve_forever,daemon=True).start()
 path=pathlib.Path(d)
 sub=(root/'Subscription.swift').read_text().replace('io.github.theaxin.vpnbar.subscription','io.github.theaxin.vpnbar.fixture.'+str(uuid.uuid4()))
 sub=sub.replace('return try FeedReader().request(url)','precondition(url.host=="example.invalid"); return try FeedReader().request(URL(string:"http://127.0.0.1:%d/")!)'%server.server_port)
 (path/'Subscription.swift').write_text(sub)
 (path/'main.swift').write_text('''import AppKit
let app=NSApplication.shared
app.setActivationPolicy(.accessory)
let address="https://example.invalid/sub?mock=1"
if CommandLine.arguments.contains("--reload"){
 let link=try Vault.load()
 precondition(link==address)
 let v=try FeedReader.fetch(link)
 precondition(v.result=="RESULT 3.0 10.0")
 try Vault.remove()
 precondition((try? Vault.load())==nil)
 print("Keychain reload, refresh, removal OK")
 exit(0)
}
let settings=Settings()
var saved=false
settings.apply={mode,day,v in saved=mode=="feed" && day==31 && v?.result=="RESULT 3.0 10.0"}
settings.show("",1)
settings.link.stringValue=address
settings.edited()
settings.day.selectItem(at:30)
precondition(!settings.save.isEnabled)
settings.check()
let deadline=Date().addingTimeInterval(12)
while settings.reading && Date()<deadline {RunLoop.main.run(until:Date().addingTimeInterval(0.1))}
print(settings.note.stringValue)
precondition(settings.preview != nil && settings.save.isEnabled)
if let file=ProcessInfo.processInfo.environment["PANEL_CAPTURE"] {
 let n=settings.window.windowNumber
 let capture=Process()
 capture.executableURL=URL(fileURLWithPath:"/usr/sbin/screencapture")
 capture.arguments=["-x","-l"+String(n),file]
 try capture.run();capture.waitUntilExit()
}
settings.commit()
precondition(saved)
print("Validated import and save OK")
''')
 flags=['-vfsoverlay',os.environ['SWIFT_OVERLAY']] if os.getenv('SWIFT_OVERLAY') else []
 subprocess.run(['swiftc',*flags,str(path/'main.swift'),str(path/'Subscription.swift'),str(root/'Settings.swift'),'-o',d+'/fixture'],check=True)
 subprocess.run([d+'/fixture'],check=True)
 subprocess.run([d+'/fixture','--reload'],check=True)
