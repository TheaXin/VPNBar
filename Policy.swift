import Foundation

enum PolicyMode:String, CaseIterable {
    case auto, direct, proxy
    func pick(country:String?,proxy:String)->String? {
        switch self {
        case .direct:return "DIRECT"
        case .proxy:return proxy
        case .auto:
            guard let country, country.range(of:"^[A-Z]{2}$",options:.regularExpression) != nil,
                  !["XX","ZZ","T1"].contains(country) else{return nil}
            return country=="CN" ? proxy:"DIRECT"
        }
    }
}

struct RouteGroup:Equatable {
    let name:String
    let current:String
    let proxies:[String]
    static func parse(_ data:Data) throws -> [RouteGroup] {
        guard let root=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let entries=root["proxies"] as? [String:[String:Any]] else {throw MonitorError.invalid}
        return entries.compactMap { name,entry -> RouteGroup? in
            guard entry["type"] as? String=="Selector", !name.isEmpty,
                  !["GLOBAL",".",".."].contains(name.uppercased()),
                  name.range(of:"openai|chatgpt|codex|claude|anthropic|\\bai\\b",options:[.regularExpression,.caseInsensitive])==nil,
                  let current=entry["now"] as? String, let all=entry["all"] as? [String],
                  all.contains("DIRECT"),all.contains(current) else{return nil}
            let proxies=all.filter { node in
                guard let type=entries[node]?["type"] as? String else{return false}
                return !["DIRECT","GLOBAL","REJECT","REJECT-DROP","PASS","COMPATIBLE"].contains(node.uppercased())
                    && !["direct","reject","rejectdrop","pass","compatible"].contains(type.lowercased())
                    && node != name
            }
            guard !proxies.isEmpty, current=="DIRECT" || proxies.contains(current) else{return nil}
            return RouteGroup(name:name,current:current,proxies:proxies)
        }.sorted{$0.name<$1.name}
    }
}

struct LocalController {
    let port:UInt16
    let token:String
    func selectors() async throws -> [RouteGroup] {
        let api=LocalAPI()
        let config=try await api.request(port:port,token:token,path:"configs")
        guard let value=try JSONSerialization.jsonObject(with:config) as? [String:Any],
              (value["mode"] as? String)?.lowercased()=="rule" else {throw ChangeError.notRule}
        return try RouteGroup.parse(await api.request(port:port,token:token,path:"proxies"))
    }
    func group(_ name:String) async throws -> RouteGroup {
        guard let group=try await selectors().first(where:{$0.name==name}) else {throw ChangeError.changed}
        return group
    }
    func write(_ name:String,_ node:String) async throws {
        guard let escaped=name.addingPercentEncoding(withAllowedCharacters:.alphanumerics) else {throw MonitorError.invalid}
        _=try await LocalAPI().request(port:port,token:token,path:"proxies/"+escaped,selection:node)
        guard try await group(name).current==node else {throw ChangeError.unverified}
    }
    static func discover(_ preferred:UInt16?) async -> [UInt16] {
        let candidates=Set([UInt16(9090),9097,9099,9091]+[preferred].compactMap{$0}).filter{$0>0}
        return await withTaskGroup(of:UInt16?.self) { jobs in
            for p in candidates {
                jobs.addTask {
                    do {
                        let data=try await LocalAPI().request(port:p,token:"",path:"version")
                        if let json=try JSONSerialization.jsonObject(with:data) as? [String:Any],json["version"] is String {return p}
                    } catch MonitorError.denied {return p}
                    catch {}
                    return nil
                }
            }
            var ports=[UInt16]()
            for await p in jobs {if let p {ports.append(p)}}
            return ports.sorted()
        }
    }
}

enum ChangeError:Error {case changed,notRule,unverified}

struct Lease:Codable {
    let port:UInt16
    let group,original,proxy:String
    var expected:String
    var pending:String?
    func validate(_ live:RouteGroup) throws {
        guard live.name==group,live.proxies.contains(proxy),
              original=="DIRECT" || live.proxies.contains(original),
              live.current==expected || live.current==pending else {throw ChangeError.changed}
    }
    @MainActor mutating func apply(_ target:String, api:LocalController, save:(Lease)->Void) async throws {
        let live=try await api.group(group)
        try validate(live)
        guard api.port==port,[original,proxy,"DIRECT"].contains(target) else {throw ChangeError.changed}
        expected=live.current
        pending=target
        save(self)
        if live.current != target {try await api.write(group,target)}
        expected=target
        pending=nil
        save(self)
    }
}
