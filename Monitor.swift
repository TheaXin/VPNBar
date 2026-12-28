import SwiftUI

@MainActor
final class Watcher: ObservableObject {
    @Published var meter=Meter()
    @Published var running=false
    @Published var summaryRows=[AppUsage]()
    @Published var summaryMessage=""
    private var preview:Task<Void,Never>?
    func hideSummary(){
        preview?.cancel()
        preview=nil
        summaryRows=[]
        summaryMessage=""
    }
    func showSummary(){
        hideSummary()
        guard !running, demo || UserDefaults.standard.bool(forKey:"showProxySummary"),
              let preferred=UInt16(port),preferred>0 else{return}
        summaryMessage=tr("正在连接本机控制器…","Connecting locally…")
        preview=Task { [weak self] in
            guard let self else {return}
            var number=preferred
            if !demo && self.secret.isEmpty && UserDefaults.standard.string(forKey:"controlPort")==nil {
                let ports=await LocalController.discover(preferred)
                guard !Task.isCancelled, self.port==String(preferred), self.secret.isEmpty else{return}
                guard ports.count==1, let candidate=ports.first else {
                    self.summaryMessage=ports.isEmpty ? tr("未找到控制器，请手动连接","No controller. Connect manually.") : tr("多个控制器，请在「查看全部」选择","Select a controller in See all")
                    return
                }
                number=candidate
                self.port=String(candidate)
            }
            let token=self.secret
            while !Task.isCancelled {
                do {
                    let input=try await (demo ? self.samples(0) : LocalAPI().read(port:number,token:token))
                    try Task.checkCancellation()
                    var snapshot=Meter()
                    snapshot.ingest(input,time:0)
                    self.summaryRows=snapshot.ranking(.proxy,session:false)
                    self.summaryMessage=""
                } catch {
                    if Task.isCancelled {return}
                    self.summaryRows=[]
                    if case MonitorError.denied=error {
                        self.summaryMessage=tr("请在「查看全部」输入密钥","Enter secret in See all")
                        return
                    }
                    self.summaryMessage=tr("请在「查看全部」检查连接","Check the controller in See all")
                    return
                }
                if demo {return}
                try? await Task.sleep(nanoseconds:2_000_000_000)
            }
        }
    }
    @Published var status=""
    @Published var port=UserDefaults.standard.string(forKey:"controlPort") ?? "9090" { didSet { if port != oldValue {secret=""} } }
    @Published var secret=""
    private var task:Task<Void,Never>?
    private var source=""
    func stop() {
        task?.cancel();task=nil;running=false;status=""
        meter.gap()
    }
    func clear(){meter=Meter()}
    func start(){
        hideSummary()
        guard let number=UInt16(port),number>0 else {status=tr("请检查端口","Invalid port");return}
        stop()
        if source != port {clear();source=port}
        if !demo && !monitorOnly { UserDefaults.standard.set(port,forKey:"controlPort") }
        running=true
        task=Task { [weak self] in
            var tick=0
            while !Task.isCancelled,let self {
                do {
                    let input=try await (demo ? self.samples(tick) : LocalAPI().read(port:number,token:self.secret))
                    try Task.checkCancellation()
                    self.meter.ingest(input,time:ProcessInfo.processInfo.systemUptime)
                    self.status=""
                    tick+=1
                } catch {
                    if Task.isCancelled {return}
                    self.meter.gap()
                    if case MonitorError.denied=error {
                        self.status=tr("认证失败，请检查密钥","Check the controller secret")
                        self.running=false
                        return
                    }
                    self.status=tr("控制端口不可用，5 秒后重试","Controller unavailable. Retrying in 5s.")
                }
                try? await Task.sleep(nanoseconds:self.status.isEmpty ? 2_000_000_000 : 5_000_000_000)
            }
        }
    }
    func samples(_ n:Int) async -> [Flow] {
        let names=["Codex","Google Chrome","ChatGPT","Claude","Mail","Safari","Safari","Mail"]
        let hosts=["api.openai.com","video.example","chatgpt.com","claude.ai","mail.example","news.example","images.example","inbox.example"]
        let sizes=[42.6,27.3,16.0,7.7,3.4,1.2,11.5,5.3]
        return names.indices.map { i in
            let bytes=sizes[i]*1_000_000+Double(n)*Double(8-i)*13000
            return Flow(id:String(i),app:names[i],host:hosts[i],path:i<6 ? .proxy:.direct,upload:bytes*0.12,download:bytes*0.88)
        }
    }
}

    func formatBytes(_ value:Double)->String {
        if value<1 {return "0 B"}
        var n=value
        var unit=0
        let units=["B","KB","MB","GB","TB","PB"]
        while n>=1000 && unit<units.count-1 {n/=1000;unit+=1}
        return String(format:unit==0 || n>=100 ? "%.0f " : "%.1f ",n)+units[unit]
    }

struct ActivityPanel:View {
    @ObservedObject var model:Watcher
    @AppStorage("showProxySummary") private var summary=true
    @State private var path=PathKind.proxy
    @State private var tab=0
    @State private var query=""
    func metric(_ title:String,_ number:String)->some View {
        VStack(alignment:.leading,spacing:5){
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(number).font(.system(size:19,weight:.semibold,design:.rounded)).lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    func name(_ app:String,_ estimate:Bool)->String {
        let label=app=="—" ? tr("未知进程","Unknown") : app
        return label+(estimate ? " ≈":"")
    }
    var body:some View {
        let meter=model.meter
        let live=meter.live.filter{$0.path==path}.sorted{$0.bytes>$1.bytes}
        let session=meter.ranking(path,session:true)
        let rank=meter.ranking(path,session:tab==1)
        let total=max(1,rank.reduce(0){$0+$1.bytes})
        let filtered=rank.filter{query.isEmpty || $0.id.localizedCaseInsensitiveContains(query)}
        let connections=live.filter{query.isEmpty || ($0.app+" "+$0.host).localizedCaseInsensitiveContains(query)}
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(tr("网络活动","Network activity")).font(.title2.bold())
                Spacer()
                Circle().fill(!model.status.isEmpty ? Color.orange : model.running ? .green:.secondary).frame(width:7,height:7)
                Text(demo ? tr("演示数据","Demo") : model.running ? (model.status.isEmpty ? tr("每 2 秒更新","Every 2 seconds"):tr("重试中","Retrying")) : tr("未监控","Stopped")).foregroundStyle(.secondary)
                Button(model.running ? tr("停止","Stop"):tr("开始","Start")) {
                    if model.running {model.stop();tab=1} else {model.start();tab=0}
                }
            }
            if !demo {
                HStack {
                    Text("127.0.0.1").foregroundStyle(.secondary)
                    TextField(tr("端口","Port"),text:$model.port).frame(width:65)
                    FindController(port:$model.port,secret:$model.secret)
                    SecureField(tr("控制密钥（可选，仅本次）","Controller secret (optional, in memory only)"),text:$model.secret)
                }.disabled(model.running)
                if !monitorOnly {
                    Toggle(tr("在用量面板显示前三名 · 密钥仅保留至退出","Show top 3 in dashboard · keep secret in memory until quit"),isOn:$summary)
                        .font(.callout)
                }
            }
            if !model.status.isEmpty {Text(model.status).foregroundStyle(.orange)}
            Picker("",selection:$path){
                Text(tr("代理","Proxy")).tag(PathKind.proxy)
                Text(tr("直连","Direct")).tag(PathKind.direct)
                Text(tr("未分类","Other")).tag(PathKind.unknown)
            }.labelsHidden().pickerStyle(.segmented)
            HStack {
                metric(tr("活跃连接","Connections"),String(live.count))
                metric(tr("当前速率","Transfer rate"),formatBytes(meter.rates[path] ?? 0)+"/s")
                metric(tr("本次新增","Session traffic"),formatBytes(session.reduce(0){$0+$1.bytes}))
                Button(tr("清零","Reset")){model.clear()}.disabled(meter.live.isEmpty && meter.totals.isEmpty)
            }
            HStack {
                Picker("",selection:$tab){
                    Text(tr("App 排行","Top apps")).tag(0)
                    Text(tr("本次累计","Session")).tag(1)
                    Text(tr("实时连接","Connections")).tag(2)
                }.labelsHidden().pickerStyle(.segmented)
                TextField(tr("筛选","Filter"),text:$query).frame(width:114)
            }
            Divider()
            ScrollView {
                LazyVStack(spacing:13) {
                    if tab==2 {
                        ForEach(connections){ f in
                            HStack {
                                Text(name(f.app,f.estimated)).frame(width:145,alignment:.leading)
                                Text(f.host).foregroundStyle(.secondary).truncationMode(.middle)
                                Spacer()
                                Text(formatBytes(f.bytes))
                            }.lineLimit(1).help("↑ "+formatBytes(f.upload)+"   ↓ "+formatBytes(f.download))
                        }
                    } else {
                        ForEach(filtered){ row in
                            VStack(spacing:5) {
                                HStack {
                                    Text(name(row.id,row.estimated)).fontWeight(.medium)
                                    Spacer()
                                    Text("↑ "+formatBytes(row.upload)+"   ↓ "+formatBytes(row.download)).font(.caption).foregroundStyle(.secondary)
                                    Text(formatBytes(row.bytes)).frame(width:91,alignment:.trailing)
                                }.lineLimit(1)
                                GeometryReader { geo in
                                    Capsule().fill(.secondary.opacity(0.12))
                                        .overlay(alignment:.leading) {
                                            Capsule().fill(path == .direct ? Color.green : Color.blue)
                                                .frame(width:geo.size.width*min(1,row.bytes/total))
                                        }
                                }.frame(height:4).help(String(format:"%.1f%%",100*row.bytes/total))
                            }
                        }
                    }
                    if !rank.isEmpty && (tab==2 ? connections.isEmpty:filtered.isEmpty) {
                        Text(tr("没有匹配项","No matches")).foregroundStyle(.secondary)
                    }
                    if rank.isEmpty {
                        Text(model.running ? tr("等待此类别的流量","Waiting for traffic") : tr("填写 Clash / Mihomo 的本机控制端口，点击开始。","Enter the local Clash / Mihomo API port and click Start."))
                            .foregroundStyle(.secondary).padding(.top,44)
                    }
                }.padding(.trailing,6)
            }
            Divider()
            Text(tab==1 ? tr("从首个快照起累计新增字节。短连接可能漏计，不等于账单。","Changes since the first sample. Short connections may be missed.") : tr("按活跃连接已上传和下载的总量排序，含打开前的传输。","Active connections by total bytes, including traffic before opening."))
            Text(tr("≈ 表示本机推断。仅显示控制器可见的连接，关闭窗口即停止监控。","≈ inferred. Only controller-visible traffic is included. Closing stops monitoring."))
        }.padding(20).monospacedDigit().frame(width:552,height:536)
    }
}

@MainActor
final class ActivityWindow:NSObject,NSWindowDelegate {
    let model=Watcher()
    var window:NSWindow?
    func show(){
        if window==nil {
            let view=NSHostingController(rootView:ActivityPanel(model:model))
            let w=NSWindow(contentViewController:view)
            w.title="VPNBar · "+tr("实时监控","Live monitor")
            w.styleMask=[.closable,.titled,.miniaturizable]
            w.isReleasedWhenClosed=false;w.delegate=self
            w.setContentSize(NSSize(width:552,height:536));w.center();window=w
        }
        NSApp.activate(ignoringOtherApps:true)
        window?.makeKeyAndOrderFront(nil)
        if demo && !model.running {model.start()}
    }
    func windowWillClose(_ notification:Notification) {
        model.stop()
        if !UserDefaults.standard.bool(forKey:"showProxySummary") {model.secret=""}
        model.clear()
        if monitorOnly {NSApp.terminate(nil)}
    }
}
