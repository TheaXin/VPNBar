import SwiftUI

struct Projection {
    let used, total, elapsed, average, allowance, projected: Double
    let reset, sample: Date
    let calendar: Calendar
    var left: Double { max(0,total-used) }
    var fraction: Double { min(1,used/total) }
    func percent(_ consumed: Bool) -> String {
        let n = consumed ? fraction * 100 : 100 - fraction * 100
        if n > 0 && n < 0.5 { return "<1%" }
        if n < 100 && n >= 99.5 { return ">99%" }
        return String(format:"%.0f%%", n)
    }
    init?(_ b: Balance, at now: Date) {
        let (cal,start,end) = cycle(now)
        guard let stamp=b.updated, stamp >= start, stamp < end,
              let u=b.used, let t=b.total, t > 0, u >= 0, u.isFinite, t.isFinite else { return nil }
        calendar=cal
        reset=end
        sample=stamp
        used=u
        total=t
        elapsed=now.timeIntervalSince(start)/end.timeIntervalSince(start)
        let (day,days)=cycleDays(stamp)
        average=u/Double(day)
        allowance=max(0,t-u)/Double(days-day+1)
        projected=t-average*Double(days)
    }
}

struct Dashboard: View {
    let feed:Watcher
    let routing:()->Void
    let plan: Projection?
    let stamp: Date?
    let usedMode, busy: Bool
    let issue: String?
    let refresh, toggle, settings, website, quit, activity: () -> Void

    func gb(_ n: Double) -> String {
        if n>0 && n<0.005 { return "<0.01 GB" }
        return String(format:"%.2f GB", n)
    }
    func row(_ name:String, _ value:String) -> some View {
        HStack { Text(name).foregroundStyle(.secondary); Spacer(); Text(value) }
            .font(.callout).lineLimit(1).minimumScaleFactor(0.8)
    }
    func date(_ time:Date,_ format:String) -> String {
        let f=DateFormatter()
        f.timeZone=cycle(time).0.timeZone
        f.dateFormat=format
        return f.string(from:time)
    }
    func ring(_ size:CGFloat,_ width:CGFloat,_ part:Double,_ color:Color) -> some View {
        ZStack {
            Circle().stroke(.secondary.opacity(0.14),lineWidth:width)
            Circle().trim(from:0,to:part).stroke(color,style:StrokeStyle(lineWidth:width,lineCap:.round))
                .rotationEffect(.degrees(-90))
        }.frame(width:size,height:size)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("VPNBar").font(.system(size:17,weight:.bold))
                Spacer()
                Text(demo ? tr("演示数据","Demo") : busy ? tr("刷新中…","Updating…") : tr("每 10 分钟刷新","Every 10 min"))
                    .font(.callout).foregroundStyle(.secondary)
                Button(action:settings){Image(systemName:"gearshape")}.help(tr("设置","Settings")).disabled(demo)
            }
            if let issue {
                Label(issue,systemImage:"exclamationmark.circle").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            if let p=plan {
                let color:Color = issue == nil ? [.green,.orange,.red][level(p.used,budget(p.sample,p.total),p.total)] : .secondary
                HStack {
                    VStack(alignment:.leading,spacing:4) {
                        Text(usedMode ? tr("本期已用流量","Used this cycle") : tr("本期剩余流量","Remaining this cycle")).font(.callout).foregroundStyle(.secondary)
                        Text(p.percent(usedMode)).font(.system(size:33,weight:.semibold,design:.rounded))
                        Text((usedMode ? tr("剩余 ","Remaining ") : tr("已使用 ","Used "))+p.percent(!usedMode)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    ZStack {
                        ring(86,8,p.fraction,color)
                        ring(48,3,p.elapsed,.secondary.opacity(0.7))
                    }.padding(4).accessibilityHidden(true)
                }
                HStack(spacing:6) {
                    Circle().fill(color).frame(width:7,height:7)
                    Text(tr("流量已用 ","Used ")+p.percent(true))
                    Spacer()
                    Circle().fill(.secondary).frame(width:7,height:7)
                    Text(tr("时间已过 ","Time elapsed ")+String(format:"%.0f%%",p.elapsed*100))
                }.font(.caption).foregroundStyle(.secondary)
                row(tr("已用 / 总量","Used / total"),gb(p.used)+" / "+gb(p.total))
                row(tr("剩余流量","Remaining"),gb(p.left))
                if issue == nil {
                    row(tr("实际日均","Daily average"),gb(p.average))
                    row(tr("剩余日均可用","Daily allowance"),gb(p.allowance)).help(tr("剩余额度按含今天的剩余自然日均分","Remaining data divided by days left, including today"))
                    row(p.projected < 0 ? tr("预计超额","Projected overage") : tr("预计结余","Projected balance"),gb(abs(p.projected)))
                        .help(tr("按本期已开始的自然日估算","Based on calendar days started this cycle"))
                }
                let mins=max(0,Int(ceil(p.reset.timeIntervalSinceNow/60)))
                row(tr("距重置 ","Reset in ") + (mins<60 ? "\(mins) min" : tr("\(mins/1440) 天 \(mins%1440/60) 小时","\(mins/1440)d \(mins%1440/60)h")),date(p.reset,"MM-dd HH:mm"))
            } else if mode.isEmpty {
                VStack(spacing:6) {
                    Button(tr("添加订阅","Add subscription"),action:settings).buttonStyle(.borderedProminent)
                    Text(tr("粘贴链接 → 验证 → 保存","Paste URL → Verify → Save")).font(.callout).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity)
            } else if issue == nil {
                Text(tr("正在获取本期数据…","Loading this cycle…"))
            }
            if let stamp {row(tr("上次更新","Last update"),date(stamp,"MM-dd HH:mm:ss"))}
            if mode=="web" { Button(tr("打开速云官网","Open Suyun"),action:website) }
            Divider()
            TopApps(open:activity,feed:feed)
            Button(action:routing) {
                HStack {
                    Label(tr("智能分流","Smart routing"),systemImage:"arrow.triangle.branch")
                    Spacer()
                    Text(demo ? tr("演示","Demo") : UserDefaults.standard.data(forKey:"routingLease") == nil ? tr("设置","Set up"):tr("管理","Manage")).foregroundStyle(.secondary)
                    Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }
            Divider()
            HStack {
                Button(action:refresh){Label(tr("刷新","Refresh"),systemImage:"arrow.clockwise")}.disabled(demo || busy || mode.isEmpty)
                Spacer()
                Button(action:toggle){Label(usedMode ? tr("显示剩余","Show remaining") : tr("显示已用","Show used"),systemImage:"arrow.left.arrow.right")}.disabled(plan==nil)
                Spacer()
                Button(action:quit){Label(tr("退出","Quit"),systemImage:"power")}
            }
        }.buttonStyle(.plain).monospacedDigit().padding(18).frame(width:312).fixedSize(horizontal:false,vertical:true)
    }
}
