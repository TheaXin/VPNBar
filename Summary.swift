import SwiftUI

struct TopApps: View {
    let open:()->Void
    @ObservedObject var feed:Watcher
    @AppStorage("showProxySummary") private var enabled=true
    var body:some View {
        let apps=feed.running ? feed.meter.ranking(.proxy,session:false):feed.summaryRows
        let total=max(1,apps.reduce(0){$0+$1.bytes})
        VStack(spacing:9) {
            Button(action:open) {
                HStack {
                    Label(tr("代理流量","Proxy traffic"),systemImage:"chart.bar").font(.callout.weight(.semibold))
                    Spacer()
                    Text(demo || enabled || feed.running ? tr("查看全部","See all"):tr("连接客户端","Connect")).foregroundStyle(.secondary)
                    Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }
            if demo || enabled || feed.running {
                VStack(spacing:7) {
                    if apps.isEmpty {
                        let hint=feed.running ? feed.status:feed.summaryMessage
                        Text(hint.isEmpty ? tr("暂无活跃代理连接","No active proxy connections"):hint)
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(Array(apps.prefix(3))) { row in
                        HStack(spacing:9) {
                            Text((row.id=="—" ? tr("未知","Unknown"):row.id)+(row.estimated ? " ≈":""))
                                .frame(width:109,alignment:.leading).truncationMode(.tail)
                            GeometryReader { box in
                                Capsule().fill(.secondary.opacity(0.14)).overlay(alignment:.leading) {
                                    Capsule().fill(Color.accentColor.opacity(0.82))
                                        .frame(width:box.size.width*min(1,row.bytes/total))
                                }
                            }.frame(height:4)
                            Text(formatBytes(row.bytes)).frame(width:73,alignment:.trailing)
                        }.lineLimit(1).font(.callout).help(row.id+" · "+String(format:"%.1f%%",row.bytes/total*100))
                    }
                }.frame(height:65,alignment:apps.isEmpty ? .center:.top)
                .help(tr("按活跃代理连接累计量排序，≈ 表示推断","Active proxy connections by lifetime bytes. ≈ inferred."))
            }
        }
    }
}

struct FindController:View {
    @Binding var port:String
    @Binding var secret:String
    @State private var pending=false
    @State private var found=[UInt16]()
    @State private var tried=false
    var body:some View {
        HStack {
            Button(pending ? tr("查找中","Scanning"):tr("自动查找","Find")) {
                pending=true
                Task {
                    found=await LocalController.discover(UInt16(port))
                    if found.count==1 {select(found[0])}
                    pending=false;tried=true
                }
            }.disabled(pending)
            if found.count>1 {
                Menu(tr("选择","Pick")){ForEach(found,id:\.self){p in Button(String(p)){select(p)}}}
            } else if tried && found.isEmpty {
                Text(tr("请手填","Manual")).font(.caption)
            }
        }.help(tr("只检查本机常用端口，查找时不发送密钥","Checks common localhost ports without your secret"))
    }
    func select(_ p:UInt16){
        if String(p) != port { secret="";port=String(p) }
    }
}
