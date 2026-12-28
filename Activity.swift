import Foundation
import AppKit

enum PathKind: String, CaseIterable {
    case proxy, direct, unknown
}

struct Flow: Identifiable {
    let id: String
    var app: String
    let host: String
    let path: PathKind
    let upload, download: Double
    var estimated = false
    var bytes: Double { upload + download }
}

struct AppUsage: Identifiable {
    let id:String
    var upload = 0.0, download = 0.0
    var estimated = false
    var bytes: Double { upload + download }
}

// Mac relay attribution is intentionally conservative. Never use inferred
// process names to decide where a connection should be routed.
private func pythonProcess(_ name:String)->Bool {
    name.lowercased().range(of:"^python([23]([.][0-9]+)?)?$",options:.regularExpression) != nil
}
struct RelayIndex {
    struct Socket {
        let local, peer, owner, sent: String
    }
    var guesses: [String:String] = [:]
    init(_ text:String) {
        var sockets = [Socket]()
        for line in text.split(separator:"\n") where line.contains("ESTABLISHED") {
            let f=line.split(whereSeparator: { $0.isWhitespace })
            guard f.count>11, f[3].hasPrefix("127.0.0.1."), f[4].hasPrefix("127.0.0.1."),
                  f[5]=="ESTABLISHED", let i=f[10...].firstIndex(where:{$0.contains(":")}) else {continue}
            let owner=f[10...i].joined(separator:" ")
            sockets.append(Socket(local:String(f[3]),peer:String(f[4]),owner:owner,sent:String(f[7])))
        }
        var owners=[String:String]()
        for s in sockets { owners[s.local+"|"+s.peer]=s.owner }
        var candidates=[String:[String]]()
        for s in sockets {
            guard let relay=owners[s.peer+"|"+s.local], pythonProcess(String(relay.prefix{$0 != ":"})),
                  let count=Int(s.sent), count>128 else {continue}
            candidates[relay+"|"+s.sent,default:[]].append(s.owner)
        }
        let counts=Dictionary(grouping:sockets,by:{$0.owner+"|"+$0.sent})
        for s in sockets where pythonProcess(String(s.owner.prefix{$0 != ":"})) {
            let key=s.owner+"|"+s.sent
            guard counts[key]?.count==1, let matches=candidates[key], matches.count==1,
                  let raw=matches.first?.split(separator:":").first else {continue}
            var name=String(raw)
            if let pid=matches[0].split(separator:":").last.flatMap({Int32($0)}),
               let app=NSRunningApplication(processIdentifier:pid),
               let path=app.bundleURL?.path.components(separatedBy:".app/").first {
                name=((path as NSString).lastPathComponent as NSString).deletingPathExtension
            }
            if pythonProcess(name) { continue }
            guesses[s.local+"|"+s.peer]=name
        }
    }
    static func local() -> RelayIndex {
        let p=Process(), pipe=Pipe()
        p.executableURL=URL(fileURLWithPath:"/usr/sbin/netstat")
        p.arguments=["-anv","-p","tcp"]
        p.standardOutput=pipe; p.standardError=FileHandle.nullDevice
        guard (try? p.run()) != nil else { return RelayIndex("") }
        let data=pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return RelayIndex(String(decoding:data,as:UTF8.self))
    }
}

enum MonitorError: Error { case denied, invalid, unavailable }

struct Snapshot {
    static func decode(_ data:Data,relay:()->RelayIndex = {RelayIndex.local()}) throws -> [Flow] {
        guard let json=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              json["connections"] != nil else {throw MonitorError.invalid}
        if json["connections"] is NSNull {return []}
        guard let rows=json["connections"] as? [[String:Any]] else {throw MonitorError.invalid}
        var index:RelayIndex?
        var result=[Flow]()
        var ids=Set<String>()
        for row in rows {
            guard let id=row["id"] as? String, !id.isEmpty, ids.insert(id).inserted,
                  let m=row["metadata"] as? [String:Any],
                  let up=row["upload"] as? NSNumber,let down=row["download"] as? NSNumber,
                  up.doubleValue>=0,down.doubleValue>=0 else {continue}
            func field(_ key:String)->String { (m[key] as? String) ?? (m[key] as? NSNumber)?.stringValue ?? "" }
            let chain=(row["chains"] as? [String] ?? []).map{$0.uppercased()}
            let path:PathKind
            if chain.contains("DIRECT"){path = .direct}
            else if chain.isEmpty || chain.contains(where:{$0.hasPrefix("REJECT") || $0=="PASS"}) {path = .unknown}
            else {path = .proxy}
            var app=field("process").trimmingCharacters(in:.whitespacesAndNewlines)
            if app.isEmpty {app=(field("processPath") as NSString).lastPathComponent}
            app=(app as NSString).lastPathComponent
            if let bundle=field("processPath").components(separatedBy:".app/").dropLast().first {
                app=(bundle as NSString).lastPathComponent
            }
            var guess=false
            if pythonProcess(app),field("sourceIP")=="127.0.0.1",field("network")=="tcp" {
                if index==nil {index=relay()}
                let key="127.0.0.1."+field("sourcePort")+"|127.0.0.1."+field("inboundPort")
                if let name=index?.guesses[key] { app=name; guess=true }
            }
            if app.lowercased()=="codex" || app.hasPrefix("Codex ("){app="Codex"}
            if let helper=app.range(of:" Helper( [(][^)]*[)])?$",options:.regularExpression) {
                app=String(app[..<helper.lowerBound])
            } else if app.hasPrefix("Google Chrome He"){app="Google Chrome"}
            if app.isEmpty, !field("bundleIdentifier").isEmpty,
               let bundle=NSWorkspace.shared.urlForApplication(withBundleIdentifier:field("bundleIdentifier")) {
                app=bundle.deletingPathExtension().lastPathComponent
            }
            let host=[field("host"),field("sniffHost"),field("destinationIP")].first{!$0.isEmpty} ?? "—"
            result.append(Flow(id:id,app:app.isEmpty ? "—" : app,host:host,path:path,upload:up.doubleValue,download:down.doubleValue,estimated:guess))
        }
        if !rows.isEmpty && result.isEmpty {throw MonitorError.invalid}
        return result
    }
}

struct Meter {
    var live=[Flow]()
    var totals=[PathKind:[String:AppUsage]]()
    var rates=[PathKind:Double]()
    private var previous=[String:Flow]()
    private var last:TimeInterval?
    static func add(_ item:Flow,up:Double,down:Double,to table:inout [String:AppUsage]) {
        var row=table[item.app] ?? AppUsage(id:item.app)
        row.upload += up; row.download += down
        row.estimated = row.estimated || item.estimated
        table[item.app]=row
    }
    mutating func ingest(_ input:[Flow],time:TimeInterval) {
        var next=[String:Flow]()
        rates.removeAll()
        for var item in input {
            let old=previous[item.id]
            if let old,old.estimated && item.app=="Python" { item.app=old.app; item.estimated=true }
            next[item.id]=item
            guard let last, time>last else {continue}
            let u=max(0,item.upload-(old?.upload ?? 0))
            let d=max(0,item.download-(old?.download ?? 0))
            guard u+d>0 else {continue}
            rates[item.path,default:0]+=(u+d)/(time-last)
            Self.add(item,up:u,down:d,to:&totals[item.path,default:[:]])
        }
        previous=next;last=time;live=Array(next.values)
    }
    mutating func gap() {
        last=nil;previous.removeAll();live.removeAll();rates.removeAll()
    }
    func ranking(_ path:PathKind,session:Bool)->[AppUsage] {
        var rows=totals[path] ?? [:]
        if !session {
            rows.removeAll()
            for f in live where f.path==path {Self.add(f,up:f.upload,down:f.download,to:&rows)}
        }
        return rows.values.sorted{$0.bytes==$1.bytes ? $0.id<$1.id : $0.bytes>$1.bytes}
    }
}

final class LocalAPI:NSObject,URLSessionTaskDelegate,@unchecked Sendable {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void){completionHandler(nil)}
    func read(port:UInt16,token:String) async throws -> [Flow] {
        try Snapshot.decode(await request(port:port,token:token,path:"connections"))
    }
    func request(port:UInt16, token:String, path:String, selection:String?=nil) async throws -> Data {
        guard port>0, !token.contains("\n"), !token.contains("\r"),
              let url=URL(string:"http://127.0.0.1:\(port)/"+path), url.host=="127.0.0.1" else {throw MonitorError.invalid}
        let config=URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary=["HTTPEnable":0,"HTTPSEnable":0,"SOCKSEnable":0,"ProxyAutoConfigEnable":0,"ProxyAutoDiscoveryEnable":0]
        config.urlCache=nil;config.httpCookieStorage=nil;config.urlCredentialStorage=nil
        config.timeoutIntervalForRequest=3;config.timeoutIntervalForResource=5
        let session=URLSession(configuration:config,delegate:self,delegateQueue:nil)
        defer {session.invalidateAndCancel()}
        var request=URLRequest(url:url)
        if let selection {
            request.httpMethod="PUT"
            request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            request.httpBody=try JSONEncoder().encode(["name":selection])
        }
        if !token.isEmpty {request.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")}
        let (data,response)=try await session.data(for:request)
        guard let http=response as? HTTPURLResponse else {throw MonitorError.invalid}
        if [401,403].contains(http.statusCode){throw MonitorError.denied}
        guard http.statusCode==200 || (selection != nil && http.statusCode==204) else {throw MonitorError.unavailable}
        return data
    }
}
