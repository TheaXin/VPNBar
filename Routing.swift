import SwiftUI
import Network

// Fixed URL, direct interface and country code only. No proxy settings are written.
enum ExitRegion {
    static func country(_ device:String) async -> String? {
        await Task.detached {
            guard device.range(of:"^en[0-9]+$",options:.regularExpression) != nil else{return nil}
            let p=Process(), pipe=Pipe()
            p.executableURL=URL(fileURLWithPath:"/usr/bin/curl")
            p.arguments=["-q","--noproxy","*","--interface","if!"+device,"--fail","--silent","--max-time","5","--max-filesize","4096","https://1.1.1.1/cdn-cgi/trace"]
            p.standardOutput=pipe;p.standardError=FileHandle.nullDevice
            guard (try? p.run()) != nil else{return nil}
            let data=pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            guard p.terminationStatus==0 else{return nil}
            return String(decoding:data,as:UTF8.self).split(whereSeparator:{$0.isNewline})
                .first(where:{$0.hasPrefix("loc=")}).map{String($0.dropFirst(4))}
        }.value
    }
}

@MainActor
final class Router:ObservableObject {
    @Published var port=UserDefaults.standard.string(forKey:"controlPort") ?? "9090" {
        didSet {if oldValue != port {secret="";groups=[];group="";node=""}}
    }
    @Published var secret=""
    @Published var groups=[RouteGroup]()
    @Published var group="" {didSet {
        if let g=selected {node=g.current=="DIRECT" ? g.proxies.first ?? "":g.current}
    }}
    @Published var node=""
    @Published var strategy=PolicyMode.auto
    @Published var status=""
    @Published var busy=false
    @Published var lease:Lease?
    @Published var enabled=false
    var selected:RouteGroup? {groups.first{$0.name==group}}
    private var network:NWPathMonitor?
    private var timer:Timer?
    private var queued=false
    private var device=""
    private let key="routingLease"
    init() {
        if !demo,let data=UserDefaults.standard.data(forKey:key),let old=try? JSONDecoder().decode(Lease.self,from:data) {
            lease=old;port=String(old.port);group=old.group;node=old.proxy
            status=tr("上次未完成恢复。请检查客户端并恢复原选择。","Restore the previous selection before continuing.")
        }
        if demo {
            groups=[RouteGroup(name:"General",current:"Auto Select",proxies:["Auto Select","Travel"])]
            group="General";node="Auto Select";status=tr("演示模式不会修改代理。","Demo mode does not change routing.")
        }
    }
    func message(_ error:Error)->String {
        switch error {
        case MonitorError.denied:return tr("认证失败，请检查密钥。","Check the controller secret.")
        case ChangeError.notRule:return tr("请先在客户端切换到规则模式。","Enable Rule mode in your client first.")
        case ChangeError.changed:return tr("策略组已被外部修改，已暂停，未覆盖新选择。","The group changed externally. Paused without overwriting it.")
        case ChangeError.unverified:return tr("写入后未通过复核，请检查客户端。","Verification failed. Check your client.")
        default:return tr("无法连接，请核对本机端口和客户端。","Check the local controller and port.")
        }
    }
    func connect(){
        guard !busy,!demo,lease==nil,let p=UInt16(port),p>0 else{return}
        busy=true;groups=[];group="";node=""
        Task {
            defer {busy=false}
            do {
                groups=try await LocalController(port:p,token:secret).selectors()
                group=groups.first?.name ?? ""
                status=groups.isEmpty ? tr("未找到同时包含 DIRECT 和代理的可选组。仍可使用监控。","No selector with DIRECT and a proxy. Monitoring is still available."):tr("已读取策略组，尚未修改。","Groups loaded. No changes yet.")
            } catch {status=message(error)}
        }
    }
    private func journal(_ value:Lease){
        lease=value
        UserDefaults.standard.set(try? JSONEncoder().encode(value),forKey:key)
    }
    private func reset(){
        pause()
        UserDefaults.standard.removeObject(forKey:key)
        lease=nil;secret="";group="";node="";groups=[]
    }
    func pause(){
        enabled=false;queued=false;network?.cancel();network=nil;timer?.invalidate();timer=nil
    }
    func enable(){
        guard !busy,!demo,lease==nil,let p=UInt16(port),let g=selected,g.proxies.contains(node) else{return}
        journal(Lease(port:p,group:g.name,original:g.current,proxy:node,expected:g.current))
        enabled=true
        evaluate()
    }
    func evaluate(){
        guard enabled else{return}
        if busy {queued=true;return}
        network?.cancel();network=nil;timer?.invalidate();timer=nil
        if strategy != .auto {apply(country:nil);return}
        status=tr("正在识别直连出口…","Checking direct network…")
        let path=NWPathMonitor()
        network=path
        path.pathUpdateHandler={ [weak self,weak path] update in
            let name=update.availableInterfaces.first(where:{($0.type == .wifi || $0.type == .wiredEthernet) && update.usesInterfaceType($0.type)})?.name
            Task { @MainActor in
                guard let self,let path,self.network===path else{return}
                self.device=name ?? ""
                self.detect()
            }
        }
        path.start(queue:DispatchQueue(label:"VPNBar.region"))
        timer=Timer.scheduledTimer(withTimeInterval:600,repeats:true){[weak self] _ in
            Task { @MainActor in self?.detect() }
        }
    }
    private func detect(){
        guard enabled,strategy == .auto else{return}
        if busy {queued=true;return}
        busy=true
        let iface=device
        Task {
            let code=await ExitRegion.country(iface)
            busy=false
            if queued {queued=false;evaluate();return}
            apply(country:code)
        }
    }
    private func apply(country:String?){
        guard enabled,var state=lease else{return}
        guard let target=strategy.pick(country:country,proxy:state.proxy) else{
            status=tr("未识别出口，保持原选择。","Unknown network. Selection unchanged.")
            return
        }
        busy=true
        Task {
            defer {
                busy=false
                if queued {queued=false;evaluate()}
            }
            do {
                try await state.apply(target,api:LocalController(port:state.port,token:secret),save:journal)
                let place=country.map{($0+" · ")} ?? ""
                status=place+tr("已复核选择 ","Verified selection ")+target
            } catch {pause();status=message(error)}
        }
    }
    func restore() async ->Bool {
        guard !busy else{return false}
        guard var state=lease else{return true}
        pause();busy=true
        defer {busy=false}
        do {
            try await state.apply(state.original,api:LocalController(port:state.port,token:secret),save:journal)
            reset();status=tr("已恢复原选择。","Original selection restored.")
            return true
        } catch {status=message(error);return false}
    }
    func relinquish(){
        guard !busy else{return}
        reset()
        status=tr("已保留客户端当前选择。","Kept the current client selection.")
    }
}

struct RoutingPanel:View {
    @ObservedObject var router:Router
    @State var confirm=false
    @State var keep=false
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack {
                Text(tr("智能分流","Smart routing")).font(.title2.bold())
                Spacer()
                Text(router.enabled ? tr("管理中","Active") : tr("未启用","Off")).foregroundStyle(.secondary)
            }
            HStack {
                Text("127.0.0.1")
                TextField(tr("端口","Port"),text:$router.port).frame(width:66)
                FindController(port:$router.port,secret:$router.secret)
                Spacer()
                Button(tr("读取策略组","Load groups")){router.connect()}
            }.disabled(demo || router.lease != nil || router.busy)
            SecureField(tr("控制密钥（可选，只保留在内存中）","Optional controller secret · held in memory"),text:$router.secret)
                .disabled(demo || router.enabled || router.busy)
            if let state=router.lease {
                Text(state.group+"  ·  "+tr("原选择 ","Original ")+state.original).lineLimit(1)
                Text(tr("代理目标 ","Proxy ")+state.proxy).lineLimit(1)
            } else {
                Picker(tr("普通流量组","General group"),selection:$router.group) {
                    if router.groups.isEmpty {Text("—").tag("")}
                    ForEach(router.groups,id:\.name){g in Text(g.name).tag(g.name)}
                }.disabled(router.busy)
                Picker(tr("代理目标","Proxy target"),selection:$router.node) {
                    if router.selected==nil {Text("—").tag("")}
                    ForEach(router.selected?.proxies ?? [],id:\.self){n in Text(n).tag(n)}
                }.disabled(router.busy)
            }
            Picker("",selection:$router.strategy){
                Text(tr("自动","Auto")).tag(PolicyMode.auto)
                Text(tr("直连优先","Direct first")).tag(PolicyMode.direct)
                Text(tr("代理优先","Proxy first")).tag(PolicyMode.proxy)
            }.labelsHidden().pickerStyle(.segmented).disabled(router.busy || (router.lease != nil && !router.enabled))
            .onChange(of:router.strategy){_,_ in if router.enabled {router.evaluate()}}
            Text(tr("仅切换选定组。自动模式通过 Cloudflare 识别出口，大陆选代理，其他地区选 DIRECT。请将 AI 等固定代理规则放在独立组。","Only the selected group changes. Auto checks Cloudflare: CN uses your proxy, other regions use DIRECT. Keep AI routes in a separate group."))
                .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Text(router.status).font(.callout).lineLimit(3)
            Spacer()
            HStack {
                if router.lease != nil {
                    Button(tr("保留现状并停止","Stop and keep")){keep=true}
                    Spacer()
                    if router.enabled { Button(tr("重新检测","Recheck")){router.evaluate()} }
                    Button(tr("恢复并停止","Restore and stop")){Task{_=await router.restore()}}
                } else {
                    Text(tr("需 Clash / Mihomo 规则模式","Requires Clash / Mihomo Rule mode")).font(.caption)
                    Spacer()
                    Button(tr("启用分流","Enable")){confirm=true}.disabled(demo || router.selected==nil || router.node.isEmpty)
                        .buttonStyle(.borderedProminent)
                }
            }.disabled(router.busy)
        }.padding(22).frame(width:470,height:440)
        .alert(tr("允许更改策略组？","Allow group changes?"),isPresented:$confirm) {
            Button(tr("启用","Enable")){router.enable()}
            Button(tr("取消","Cancel"),role:.cancel){}
        } message:{
            Text(router.group+" · "+(router.selected?.current ?? "")+" → "+(router.strategy == .auto ? "DIRECT / "+router.node : router.strategy.pick(country:nil,proxy:router.node) ?? "")+"\n"+tr("该组所有流量都会受影响。关闭窗口仍管理，退出时尝试恢复。","Affects all traffic in this group. Continues when closed. Tries to restore on quit."))
        }
        .alert(tr("不恢复原选择？","Keep the current selection?"),isPresented:$keep){
            Button(tr("保留并停止","Keep and stop")){router.relinquish()}
            Button(tr("取消","Cancel"),role:.cancel){}
        }
    }
}
