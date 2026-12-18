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
 [NSColor(srgbRed:0.25,green:1,blue:0.46,alpha:1),NSColor(srgbRed:1,green:0.62,blue:0.09,alpha:1),NSColor(srgbRed:1,green:0.22,blue:0.22,alpha:1)][i]
}
func glassPanel(_ content:UsageView)->NSView {
 let wrapper=NSView(frame:content.bounds)
 wrapper.setFrameOrigin(.zero)
 wrapper.appearance=NSAppearance(named:.darkAqua)
 wrapper.wantsLayer=true;wrapper.layer?.cornerRadius=18;wrapper.layer?.masksToBounds=true
 content.autoresizingMask=[.width,.height]
 let frame=wrapper.bounds
 if let type=NSClassFromString("NSGlassEffectView") as? NSView.Type,
    let glass=type.perform(NSSelectorFromString("new"))?.takeRetainedValue() as? NSView,
    glass.responds(to:NSSelectorFromString("setContentView:")),
    glass.responds(to:NSSelectorFromString("setCornerRadius:")){
   glass.frame=frame
   if glass.responds(to:NSSelectorFromString("setStyle:")){glass.setValue(1,forKey:"style")}
   if glass.responds(to:NSSelectorFromString("setTintColor:")){
    glass.setValue(NSColor.black.withAlphaComponent(0.42),forKey:"tintColor")
   }
   glass.setValue(18.0,forKey:"cornerRadius")
   glass.setValue(content,forKey:"contentView")
   wrapper.addSubview(glass)
 } else {
   let blur=NSVisualEffectView(frame:frame)
   blur.material = .popover;blur.state = .active
   blur.wantsLayer=true;blur.layer?.cornerRadius=18;blur.layer?.masksToBounds=true
   blur.addSubview(content);wrapper.addSubview(blur)
 }
 return wrapper
}
final class UsageView:NSView {
 override var isFlipped:Bool {true}
 init(_ b:Balance,_ busy:Bool,_ stale:Bool){
  super.init(frame:NSRect(x:0,y:0,width:268,height:252))
  let dim=NSColor.white.withAlphaComponent(0.88)
  var accent=dim
  if !stale,let u=b.used,let t=b.total,let when=b.updated {
   let hue=warningInk(level(u,budget(when,t),t))
   accent=NSColor(srgbRed:hue.redComponent,green:hue.greenComponent,blue:hue.blueComponent,alpha:1).blended(withFraction:0.18,of:.gray) ?? hue
  }
  func label(_ s:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ weight:NSFont.Weight = .regular,_ color:NSColor = .white,_ right:Bool=false){
   let l=NSTextField(labelWithString:s)
   l.font = .systemFont(ofSize:size,weight:weight)
   l.textColor=color
   l.sizeToFit()
   if !right && (y==48 || y==78 || y==128) {
    let maxWidth:CGFloat = y==128 ? 119 : 174
    while l.frame.width>maxWidth && (l.font?.pointSize ?? 0)>10 {
     l.font = .systemFont(ofSize:(l.font?.pointSize ?? size)-1,weight:weight)
     l.sizeToFit()
    }
   }
   l.setFrameOrigin(NSPoint(x:right ? x-l.frame.width : x,y:y))
   addSubview(l)
  }
  func rule(_ y:CGFloat){
   let line=NSBox(frame:NSRect(x:14,y:y,width:240,height:1))
   line.boxType = .separator
   addSubview(line)
  }
  label("VPNBar",14,9,13,.medium)
  label(demo ? "演示" : mode=="feed" ? "订阅" : mode=="web" ? "速云" : "未设置",254,10,11,.regular,dim,true)
  label("剩余流量",14,33,11,.regular,dim)
  let valid=b.used != nil && b.total != nil
  let u=b.used ?? 0,t=b.total ?? 0
  let amount=valid ? String(format:"%.2f GB",max(0,t-u)) : "—"
  label(amount,13,48,amount.count>11 ? 17 : 22,.medium)
  label(valid ? String(format:"已用 %.2f / 共 %.2f GB",u,t) : "等待用量数据",14,78,11,.regular,dim)
  let pct=valid && t>0 ? max(0,1-u/t) : 0
  let ring=NSImage(size:NSSize(width:62,height:62),flipped:false){_ in
   for (fraction,color) in [(1.0,NSColor.tertiaryLabelColor.withAlphaComponent(0.18)),(pct,stale ? dim : accent)] where fraction>0 {
    let path=NSBezierPath()
    path.appendArc(withCenter:NSPoint(x:31,y:31),radius:27,startAngle:90,endAngle:90-360*fraction,clockwise:true)
    path.lineWidth=4;path.lineCapStyle = .round
    color.setStroke();path.stroke()
   }
   return true
  }
  let iv=NSImageView(frame:NSRect(x:193,y:31,width:62,height:62))
  iv.image=ring;addSubview(iv)
  label(b.remaining,0,54,13,.medium)
  if let l=subviews.last as? NSTextField {l.setFrameOrigin(NSPoint(x:224-l.frame.width/2,y:54))}
  rule(102)
  let values=daily(b)
  for j in 0...1 {
   let x=CGFloat(14+j*123)
   label(j==0 ? "日均可用" : "实际日均用量",x,111,11,.regular,dim)
   label(values[j].components(separatedBy:"    ").last ?? "—",x,128,13,.medium)
  }
  rule(153)
  let parts=resetLabel(Date()).components(separatedBy:"   ·   ")
  label(parts[0],14,162,12,.regular)
  label(parts.last ?? "",254,162,12,.regular,dim,true)
  let f=DateFormatter();f.dateFormat=stale ? "MM-dd HH:mm" : "HH:mm"
  let stamp=b.updated.map{f.string(from:$0)+" 更新"} ?? "尚未同步"
  label(busy ? "正在刷新…" : b.status=="login" ? "请重新登录" : mode.isEmpty ? "点击设置添加订阅" : stale ? "暂未同步" : "每 10 分钟刷新",14,185,11,.regular,dim)
  rule(207)
  label(stamp,254,185,11,.regular,dim,true)
 }
 required init?(coder:NSCoder){fatalError()}
}

final class GlassWindow:NSPanel {
 override var canBecomeKey:Bool {true}
 override func cancelOperation(_ sender:Any?){orderOut(nil)}
}
class Quota:NSObject,NSApplicationDelegate,NSWindowDelegate {
 let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
 var b=(try? JSONDecoder().decode(Balance.self,from:Data(contentsOf:state))) ?? Balance()
 let settings=Settings()
 var generation=0
 var lastError:String?
 var busy=false
 func applicationDidFinishLaunching(_ notification:Notification){
  configurePanel()
  if CommandLine.arguments.contains("--demo") {
   b.receive("RESULT 12 500")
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
   if traffic==nil && !mode.isEmpty {self.refresh()}
  }
  if mode.isEmpty {b=Balance();draw();configureSource()} else {refresh()}
  Timer.scheduledTimer(withTimeInterval:600,repeats:true){[weak self] _ in self?.refresh()}.tolerance=3
 }
 func draw(){
  let login=mode=="web" && b.status=="login"
  let stale=b.status != "ok" || Date().timeIntervalSince(b.updated ?? .distantPast)>720
  let title=login ? "速云需登录" : (b.used==nil ? "VPNBar" : (stale ? "~" : "")+b.remaining)
  let btn=item.button
  btn?.image=NSImage(systemSymbolName:"globe",accessibilityDescription:"VPNBar 流量")?.withSymbolConfiguration(.init(pointSize:13,weight:.medium))
  btn?.image?.isTemplate=true
  btn?.imagePosition = .imageLeading
  if !stale,let u=b.used,let t=b.total,let when=b.updated {
   let limit=budget(when,t)
   let i=level(u,limit,t)
   let label=["绿色","超过预算","用量预警"][i]
   let ink=warningInk(i)
   let text=NSAttributedString(string:title,attributes:[.foregroundColor:ink,.font:NSFont.systemFont(ofSize:13,weight:.semibold)])
   let badge=NSImage(size:NSSize(width:ceil(text.size().width)+19,height:18),flipped:false){ _ in
    ink.setStroke()
    let grid=NSBezierPath()
    grid.lineWidth=1.15
    grid.appendOval(in:NSRect(x:1,y:2,width:14,height:14))
    grid.appendOval(in:NSRect(x:5,y:2,width:6,height:14))
    grid.move(to:NSPoint(x:1,y:9));grid.line(to:NSPoint(x:15,y:9))
    grid.stroke()
    text.draw(at:NSPoint(x:19,y:round((18-text.size().height)/2)))
    return true
   }
   badge.isTemplate=false
   btn?.title=""
   btn?.imagePosition = .imageOnly
   btn?.image=badge
   btn?.setAccessibilityLabel("VPNBar 剩余 "+title+"，"+label)
  }else{
   btn?.setAccessibilityLabel("VPNBar "+title)
   btn?.contentTintColor=nil
   btn?.attributedTitle=NSAttributedString(string:title)
  }
  btn?.toolTip=lastError ?? "VPNBar · 剩余 "+b.remaining
  btn?.target=self
  btn?.action = #selector(toggle)
  let content=UsageView(b,busy,stale)
  func action(_ name:String,_ symbol:String,_ selector:Selector,_ x:CGFloat,_ width:CGFloat)->NSButton {
   let button=NSButton(title:name,target:self,action:selector)
   button.frame=NSRect(x:x,y:212,width:width,height:31)
   button.isBordered=false
   button.bezelStyle = .regularSquare
   button.setButtonType(.momentaryChange)
   button.font = .systemFont(ofSize:12,weight:.regular)
   button.image=NSImage(systemSymbolName:symbol,accessibilityDescription:nil)?.withSymbolConfiguration(.init(pointSize:11,weight:.regular))
   button.imagePosition = .imageLeft
   button.contentTintColor = .white
   button.attributedTitle=NSAttributedString(string:name,attributes:[.foregroundColor:NSColor.white,.font:NSFont.systemFont(ofSize:12,weight:.regular)])
   content.addSubview(button)
   return button
  }
  action(busy ? "刷新中" : "立即刷新","arrow.clockwise",#selector(refresh),12,77).isEnabled = !busy && !demo && !mode.isEmpty
  action(mode=="web" ? "速云官网" : "设置",mode=="web" ? "arrow.up.right.square" : "gearshape",mode=="web" ? #selector(openSite) : #selector(configureSource),100,80).isEnabled = !demo
  if mode=="web" {
   let gear=action("","slider.horizontal.3",#selector(configureSource),0,28)
   gear.frame=NSRect(x:171,y:4,width:28,height:23)
   gear.imagePosition = .imageOnly
   gear.toolTip="流量来源设置"
   gear.setAccessibilityLabel("流量来源设置")
  }
  let exitButton=action("退出","power",#selector(quit),199,55)
  exitButton.toolTip="退出 VPNBar"
  panel.contentView=glassPanel(content)
  panel.invalidateShadow()
 }
 let panel=GlassWindow(contentRect:NSRect(x:0,y:0,width:268,height:252),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
 var outside:Any?
 func configurePanel(){
  panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=false
  panel.level = .popUpMenu
  panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.transient]
  panel.hidesOnDeactivate=false
  panel.delegate=self
 }
 @objc func toggle(){
  if panel.isVisible {dismiss();return}
  let mouse=NSEvent.mouseLocation
  guard let screen=NSScreen.screens.first(where:{$0.frame.contains(mouse)}) ?? item.button?.window?.screen ?? NSScreen.main else{return}
  let frame=screen.frame
  let bar=item.button?.window?.frame
  let anchor=bar.flatMap{abs($0.midX-mouse.x)<55 ? $0.midX : nil} ?? mouse.x
  let top=min(screen.visibleFrame.maxY,frame.maxY-NSStatusBar.system.thickness)-5
  panel.setFrameTopLeftPoint(NSPoint(x:min(frame.maxX-278,max(frame.minX+10,anchor-134)),y:top))
  panel.makeKeyAndOrderFront(nil)
  outside=NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]){[weak self] _ in self?.dismiss()}
 }
 func dismiss(){
  if let m=outside {NSEvent.removeMonitor(m);outside=nil}
  panel.orderOut(nil)
 }
 func windowDidResignKey(_ notification:Notification){dismiss()}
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
     case .failure(let error): self.b.receive("RESULT error");self.lastError=(error as? FeedError ?? .network).rawValue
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
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
let menu=NSMenu()
let edit=NSMenu(title:"编辑")
edit.addItem(withTitle:"粘贴",action:#selector(NSText.paste(_:)),keyEquivalent:"v")
edit.addItem(withTitle:"全选",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
menu.addItem(withTitle:"编辑",action:nil,keyEquivalent:"").submenu=edit
app.mainMenu=menu
let delegate=Quota()
app.delegate=delegate
app.run()
