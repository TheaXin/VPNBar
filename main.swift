import SwiftUI
import AppKit
let home = FileManager.default.homeDirectoryForCurrentUser
let dir = home.appendingPathComponent("Library/Application Support/VPNBar")
let state = dir.appendingPathComponent("state.json")
struct Balance:Codable {
 var used:Double?
 var total:Double?
 var updated:Date?
 var status = "waiting"
 var checked:Date?
 var remaining:String {
  guard let t=total,let u=used else{return "—"}
  guard t>0 else{return "—"}
  let percent=max(0,100*(1-u/t))
  if percent>0 && percent<0.5{return "<1%"}
  return String(format:"%.0f%%",percent)
 }
 mutating func receive(_ line:String){
  checked=Date()
  let a=line.split(separator:" ")
  if a.count==3,a[0]=="RESULT",let u=Double(a[1]),let t=Double(a[2]),u.isFinite,t.isFinite,u>=0,t>0 {
   used=u;total=t;updated=checked;status="ok"
  }else if line=="RESULT login"{status="login"}
  else if status != "login"{status="offline"}
 }
}
let monitorOnly=CommandLine.arguments.contains("--monitor-only")
let demo = CommandLine.arguments.contains("--demo")
let prefs=UserDefaults.standard
var mode=demo ? "demo" : prefs.string(forKey:"source") ?? (FileManager.default.fileExists(atPath:state.path) ? "web" : "")
var resetDay=mode=="feed" ? min(31,max(1,prefs.integer(forKey:"resetDay"))) : 17
func cycle(_ date:Date)->(Calendar,Date,Date) {
 var c=Calendar(identifier:.gregorian)
 c.timeZone=mode=="feed" ? .current : TimeZone(identifier:"Asia/Hong_Kong")!
 let month=c.dateInterval(of:.month,for:date)!.start
 func boundary(_ offset:Int)->Date {
  let m=c.date(byAdding:.month,value:offset,to:month)!
  let d=min(resetDay,c.range(of:.day,in:.month,for:m)!.count)
  return c.date(byAdding:.day,value:d-1,to:m)!
 }
 let offset=date<boundary(0) ? -1 : 0
 return (c,boundary(offset),boundary(offset+1))
}
func resetLabel(_ date:Date)->String {
 let (cal,start,next)=cycle(date)
 if cal.isDate(date,inSameDayAs:start){return "今天重置   ·   以服务商为准"}
 let days=cal.dateComponents([.day],from:cal.startOfDay(for:date),to:next).day!
 return "距重置还有 "+String(days)+" 天   ·   "+String(cal.component(.month,from:next))+" 月 "+String(cal.component(.day,from:next))+" 日"
}
func cycleDays(_ date:Date)->(today:Int,days:Int) {
 let (c,start,end)=cycle(date)
 let days=c.dateComponents([.day],from:start,to:end).day!
 let today=c.dateComponents([.day],from:start,to:c.startOfDay(for:date)).day!+1
 return (today,days)
}
func budget(_ date:Date,_ total:Double)->Double {
 let (today,days)=cycleDays(date)
 return total*Double(today)/Double(days)
}
func daily(_ b:Balance)->[String] {
 guard let t=b.total,let u=b.used,let date=b.updated else{return ["日均可用    —","实际日均用量    —"]}
 let (today,days)=cycleDays(date)
 func show(_ n:Double)->String { String(format:"%.2f GB / 天",(n*100).rounded()/100) }
 return ["日均可用    "+show(t/Double(days)), "实际日均用量    "+show(u/Double(today))]
}
func level(_ used:Double,_ limit:Double,_ total:Double)->Int {
 if used>=total {return 2}
 if used<=limit {return 0}
 return used>=limit*1.2 ? 2 : 1
}
func details(_ b:Balance)->[String]{
 guard let u=b.used,let t=b.total else{return ["已用流量    —","剩余流量    —"]}
 return [String(format:"已用流量    %.2f / %.0f GB",u,t),String(format:"剩余流量    %.2f GB",max(0,t-u))]
}
if CommandLine.arguments.contains("--test"){
 mode="web";resetDay=17
 for (day,n) in [("2026-12-18",30),("2027-01-16",1),("2027-01-17",0),("2028-02-18",28)] {
  let label=resetLabel(ISO8601DateFormatter().date(from:day+"T00:00:00+08:00")!)
  precondition(n==0 ? label.contains("今天") : label.contains("还有 "+String(n)+" 天"))
 }
 precondition(NSImage(systemSymbolName:"globe",accessibilityDescription:nil) != nil)
 precondition(level(10,10,500)==0 && level(11,10,500)==1 && level(12,10,500)==2)
 let iso=ISO8601DateFormatter()
 for (stamp,n) in [("2026-12-17T00:00:00",1),("2026-12-18T00:00:00",2),("2026-12-18T23:59:59",2),("2027-01-01T12:00:00",16),("2027-01-16T23:59:59",31)] {
  let cap=budget(iso.date(from:stamp+"+08:00")!,500)
  precondition(abs(cap-500*Double(n)/31)<0.0001)
  if n==2 {precondition(level(28.00,cap,500)==0)}
 }
 precondition(budget(iso.date(from:"2028-03-01T00:00:00+08:00")!,290)==140)
 var b=Balance();b.receive("RESULT 25.00 500");precondition(b.remaining=="95%")
 b.receive("RESULT error");precondition(b.status=="offline" && b.remaining=="95%")
 b.receive("RESULT login");b.receive("RESULT error");precondition(b.status=="login")
 b.receive("RESULT 0 500");precondition(b.status=="ok" && b.remaining=="100%")
 b.receive("RESULT 500 500");precondition(b.remaining=="0%")
 b.receive("RESULT 30.00 500");precondition(b.remaining=="94%")
 precondition(details(b)[1].contains("470.00"))
 var test=b
 test.used=28.00
 test.updated=iso.date(from:"2026-12-18T09:00:00+08:00")
 precondition(daily(test)[0].contains("16.13") && daily(test)[1].contains("14.00"))
 resetDay=31
 precondition(cycleDays(iso.date(from:"2028-02-29T10:00:00+08:00")!).today==1)
 precondition(cycleDays(iso.date(from:"2026-02-28T10:00:00+08:00")!).days==31)
 resetDay=17
 let date=test.updated!
 let forecast=Projection(test,at:date)!
 precondition(forecast.average==14 && forecast.projected==66 && abs(forecast.allowance-472.0/30)<0.0001)
 precondition(forecast.percent(false)=="94%" && forecast.percent(true)=="6%")
 precondition(Projection(test,at:forecast.reset)==nil)
 test.used=600
 let exhausted=Projection(test,at:date)!
 precondition(exhausted.left==0 && exhausted.allowance==0 && exhausted.projected<0)
 test.used=0
 precondition(Projection(test,at:date)!.projected==500)
 print("OK",daily(test),daily(b),b.remaining,details(b),resetLabel(Date()));exit(0)
}
func run(_ file:String)->String {
 let p=Process(),pipe=Pipe()
 p.executableURL=home.appendingPathComponent(".local/bin/ego-browser")
 p.arguments=["nodejs"]
 p.environment=ProcessInfo.processInfo.environment.merging(["PATH":home.path+"/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"]){_,v in v}
 p.currentDirectoryURL=dir
 guard let url=Bundle.main.url(forResource:file,withExtension:"js"),let input=try? FileHandle(forReadingFrom:url) else{return ""}
 p.standardInput=input;p.standardOutput=pipe;p.standardError=pipe
 do{try p.run()}catch{return ""}
 DispatchQueue.global().asyncAfter(deadline:.now()+85){if p.isRunning{p.terminate()}}
 let data=pipe.fileHandleForReading.readDataToEndOfFile()
 p.waitUntilExit()
 return String(decoding:data,as:UTF8.self).components(separatedBy:"\n").first{$0.hasPrefix("RESULT ")} ?? ""
}
func warningInk(_ i:Int)->NSColor {
 let rgb:[(CGFloat,CGFloat,CGFloat)]=[(139,214,146),(239,186,118),(235,139,139)]
 let (r,g,b)=rgb[i]
 return NSColor(displayP3Red:r/255,green:g/255,blue:b/255,alpha:1)
}
@MainActor
class Quota:NSObject,NSApplicationDelegate,NSWindowDelegate,NSPopoverDelegate {
 let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
 var b=(demo || monitorOnly) ? Balance() : (try? JSONDecoder().decode(Balance.self,from:Data(contentsOf:state))) ?? Balance()
 let settings=Settings()
 var generation=0
 var lastError:String?
 var busy=false
 func applicationDidFinishLaunching(_ notification:Notification){
  UserDefaults.standard.register(defaults:["showProxySummary":true])
  panel.behavior = .transient
  panel.delegate=self
  if monitorOnly {
   item.button?.title="VPNBar"
   item.button?.target=self
   item.button?.action = #selector(activity)
   activity()
   return
  }
  if CommandLine.arguments.contains("--dashboard") {
   DispatchQueue.main.async { [weak self] in self?.openDashboard() }
  }
  if CommandLine.arguments.contains("--demo") {
   b.receive("RESULT 128 500")
   draw()
   return
  }
  settings.apply={ [weak self] source,day,traffic in
   guard let self=self else{return}
   self.generation+=1;self.busy=false;self.lastError=nil
   if mode != source || traffic != nil {self.b=Balance()}
   mode=source;resetDay=day
   prefs.set(source,forKey:"source");prefs.set(day,forKey:"resetDay")
   if let traffic=traffic {self.b.receive(traffic.result)}
   self.persist();self.draw()
   if traffic != nil { DispatchQueue.main.async { self.openDashboard() } }
   if traffic==nil && !mode.isEmpty {self.refresh()}
  }
  if mode.isEmpty {b=Balance();draw();openDashboard()} else {refresh()}
  if router.lease != nil {routing()}
  Timer.scheduledTimer(withTimeInterval:600,repeats:true){[weak self] _ in Task { @MainActor in self?.refresh() }}.tolerance=3
 }
 private lazy var router=Router()
 private var routeWindow:NSWindow?
 func routing(){
  dismiss()
  if routeWindow==nil {
   let controller=NSHostingController(rootView:RoutingPanel(router:router))
   let window=NSWindow(contentViewController:controller)
   window.title="VPNBar · "+tr("智能分流","Smart routing")
   window.styleMask=[.titled,.closable]
   window.isReleasedWhenClosed=false
   window.center()
   routeWindow=window
  }
  NSApp.activate(ignoringOtherApps:true)
  routeWindow?.makeKeyAndOrderFront(nil)
 }
 func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
  if demo || monitorOnly || router.lease==nil {return .terminateNow}
  if router.busy {routing();return .terminateCancel}
  Task { @MainActor in
   let ok=await router.restore()
   if !ok {routing()}
   sender.reply(toApplicationShouldTerminate:ok)
  }
  return .terminateLater
 }
 @MainActor private lazy var monitor=ActivityWindow()
 @objc func activity(){dismiss();Task { @MainActor in self.monitor.show() }}
 private var fallback:NSWindow?
 private var fallbackHost:NSHostingController<Dashboard>?
 func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
  if monitorOnly { activity();return true }
  if settings.window.isVisible { settings.window.makeKeyAndOrderFront(nil) }
  else { openDashboard() }
  return false
 }
 func openDashboard(){
  dismiss()
  draw()
  guard let detail=host?.rootView else{return}
  if fallback==nil {
   let controller=NSHostingController(rootView:detail)
   let window=NSWindow(contentViewController:controller)
   window.title="VPNBar"
   window.styleMask=[.titled,.closable]
   window.isReleasedWhenClosed=false
   window.setContentSize(controller.view.fittingSize)
   window.center()
   window.delegate=self
   fallbackHost=controller
   fallback=window
  }
  NSApp.activate(ignoringOtherApps:true)
  fallback?.makeKeyAndOrderFront(nil)
  monitor.model.showSummary()
 }
 let panel=NSPopover()
 var host:NSHostingController<Dashboard>?
 var showUsed = !demo && prefs.bool(forKey:"showUsed")
 func switchDisplay(){
  showUsed.toggle()
  if !demo {prefs.set(showUsed,forKey:"showUsed")}
  draw()
 }
 func draw(){
  let now=Date()
  let plan=Projection(b,at:now)
  var issue=lastError
  if b.status=="login" {issue=tr("请登录速云后刷新","Sign in to Suyun and refresh.")}
  else if b.status=="offline" && issue==nil {issue=tr("刷新失败，请检查网络","Refresh failed. Check your network.")}
  else if !demo, let stamp=b.updated, plan==nil || now.timeIntervalSince(stamp)>720 || !cycle(now).0.isDate(now,inSameDayAs:stamp) {
   issue=issue ?? tr("数据已过期，请刷新","Out of date. Refresh to update.")
  }
  let title=plan?.percent(showUsed) ?? "—"
  let ink:NSColor
  if let plan,let stamp=b.updated,issue==nil {
   ink=warningInk(level(plan.used,budget(stamp,plan.total),plan.total))
  }else{ink = .secondaryLabelColor}
  let btn=item.button
  let header=NSAttributedString(string:"VPN",attributes:[.font:NSFont.systemFont(ofSize:10,weight:.semibold),.foregroundColor:NSColor.labelColor])
  let value=NSAttributedString(string:title,attributes:[.font:NSFont.systemFont(ofSize:12.5,weight:.semibold),.foregroundColor:ink])
  let width=max(30,ceil(value.size().width))
  let badge=NSImage(size:NSSize(width:width,height:24),flipped:false){ _ in
   header.draw(at:NSPoint(x:0,y:13))
   value.draw(at:NSPoint(x:0,y:-1))
   return true
  }
  btn?.image=badge
  btn?.imagePosition = .imageOnly
  btn?.imageScaling = .scaleNone
  let hint=issue ?? (showUsed ? tr("已用 ","Used ") : tr("剩余 ","Remaining "))+title
  btn?.setAccessibilityLabel("VPNBar "+hint)
  btn?.toolTip=hint
  btn?.target=self
  btn?.action = #selector(toggle)
  let detail=Dashboard(feed:monitor.model,routing:routing,plan:plan,stamp:b.updated,usedMode:showUsed,busy:busy,issue:issue,
    refresh:refresh,toggle:switchDisplay,settings:configureSource,website:openSite,quit:quit,activity:activity)
  if let host {host.rootView=detail}
  else {host=NSHostingController(rootView:detail);panel.contentViewController=host}
  if let host {panel.contentSize=host.view.fittingSize}
  if let fallbackHost {
   fallbackHost.rootView=detail
   fallback?.setContentSize(fallbackHost.view.fittingSize)
  }
 }
 @objc func toggle(){
  if panel.isShown || fallback?.isVisible==true {dismiss();return}
  draw()
  if let button=item.button {panel.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)}
 }
 func popoverDidShow(_ notification:Notification){monitor.model.showSummary()}
 func popoverDidClose(_ notification:Notification){
  if fallback?.isVisible != true {monitor.model.hideSummary()}
 }
 func windowWillClose(_ notification:Notification){monitor.model.hideSummary()}
 func windowDidMiniaturize(_ notification:Notification){monitor.model.hideSummary()}
 func windowDidDeminiaturize(_ notification:Notification){monitor.model.showSummary()}
 func dismiss(){monitor.model.hideSummary();panel.performClose(nil);fallback?.orderOut(nil)}
 func persist(){try? JSONEncoder().encode(b).write(to:state,options:.atomic)}
 @objc func configureSource(){
  dismiss();settings.show(mode,resetDay)
  if let message=lastError,mode=="feed" {settings.note.stringValue=message}
 }
 @objc func openSite(){
  dismiss()
  NSWorkspace.shared.open([URL(string:"https://www.suyun1.cc/#/more")!],withApplicationAt:URL(fileURLWithPath:"/Applications/ego lite.app"),configuration:NSWorkspace.OpenConfiguration())
 }
 @objc func quit(){NSApp.terminate(nil)}
 @objc func refresh(){
  guard !demo,!busy,!mode.isEmpty else{return}
  busy=true;draw()
  let token=generation
  if mode=="feed" {
   DispatchQueue.global(qos:.utility).async {
    let result=Result{try FeedReader.fetch(Vault.load())}
    DispatchQueue.main.async {
     guard self.generation==token else{return}
     switch result {
     case .success(let value): self.b.receive(value.result);self.lastError=nil
     case .failure(let error): self.b.receive("RESULT error");self.lastError=(error as? FeedError ?? .network).message
     }
     self.busy=false;self.persist();self.draw()
    }
   }
   return
  }
  DispatchQueue.global(qos:.utility).async {
   var line=run("read")
   if line=="RESULT error" || line.isEmpty {line=run("read")}
   let result=line
   if line != "RESULT busy" {_=run("close")}
   DispatchQueue.main.async{
    guard self.generation==token else{return}
    self.b.receive(result);self.busy=false;self.draw()
    self.persist()
   }
  }
 }
}
let app=NSApplication.shared
app.setActivationPolicy(.accessory)
if !demo && !monitorOnly {try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])}
let menu=NSMenu()
let edit=NSMenu(title:tr("编辑","Edit"))
edit.addItem(withTitle:tr("粘贴","Paste"),action:#selector(NSText.paste(_:)),keyEquivalent:"v")
edit.addItem(withTitle:tr("全选","Select All"),action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
menu.addItem(withTitle:tr("编辑","Edit"),action:nil,keyEquivalent:"").submenu=edit
app.mainMenu=menu
let delegate=MainActor.assumeIsolated { Quota() }
app.delegate=delegate
app.run()
