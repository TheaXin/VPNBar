import Foundation
import Security
import LocalAuthentication

enum FeedError: String, Error {
    case address = "请粘贴完整的 HTTPS 订阅链接，不支持单节点或带用户名的地址。"
    case denied = "订阅被拒绝，请检查链接是否有效或服务商是否限制客户端。"
    case redirect = "链接发生跳转，请使用服务商提供的最终 HTTPS 订阅地址。"
    case missing = "服务商未返回 Subscription-Userinfo 流量信息。"
    case incomplete = "缺少上传量、下载量或总额度，无法计算百分比。"
    case invalid = "流量字段格式错误，请向服务商核实。"
    case unlimited = "总额度为零或不限量，无法计算剩余百分比。"
    case network = "连接失败，请检查网络或稍后重试。"
    case limit = "请求过于频繁，请稍后再试。"
    case keychain = "无法访问钥匙串。请解锁钥匙串或重新保存订阅。"
}

struct Traffic {
    let used: UInt64
    let total: UInt64
    var result: String { "RESULT \(Double(used)/1073741824) \(Double(total)/1073741824)" }

    static func parse(_ response: HTTPURLResponse) throws -> Traffic {
        switch response.statusCode {
        case 200: break
        case 300...399: throw FeedError.redirect
        case 401,403,404,410,444: throw FeedError.denied
        case 429: throw FeedError.limit
        default: throw FeedError.network
        }
        guard let raw=response.value(forHTTPHeaderField:"Subscription-Userinfo") else { throw FeedError.missing }
        var fields=[String:UInt64]()
        for part in raw.split(separator:";") {
            let pair=part.split(separator:"=",maxSplits:1,omittingEmptySubsequences:false)
            let key=pair[0].trimmingCharacters(in:.whitespaces).lowercased()
            guard ["upload","download","total"].contains(key) else {continue}
            guard pair.count==2, fields[key]==nil,
                  let value=UInt64(pair[1].trimmingCharacters(in:.whitespaces)) else {throw FeedError.invalid}
            fields[key]=value
        }
        guard let up=fields["upload"],let down=fields["download"],let total=fields["total"] else {throw FeedError.incomplete}
        guard total>0 else {throw FeedError.unlimited}
        let (used,overflow)=up.addingReportingOverflow(down)
        guard !overflow else {throw FeedError.invalid}
        return Traffic(used:used,total:total)
    }
}

enum Vault {
    static let query:[String:Any]=[kSecClass as String:kSecClassGenericPassword,
        kSecAttrService as String:"io.github.theaxin.vpnbar.subscription",kSecAttrAccount as String:"active"]
    static func load() throws -> String {
        var q=query
        q[kSecReturnData as String]=true
        let context=LAContext()
        context.interactionNotAllowed=true
        q[kSecUseAuthenticationContext as String]=context
        var item:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&item)==errSecSuccess,
              let data=item as? Data,let text=String(data:data,encoding:.utf8) else {throw FeedError.keychain}
        return text
    }
    static func save(_ text:String) throws {
        var q=query
        let data=Data(text.utf8)
        q[kSecValueData as String]=data
        q[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        var status=SecItemAdd(q as CFDictionary,nil)
        if status==errSecDuplicateItem {
            status=SecItemUpdate(query as CFDictionary,[kSecValueData as String:data] as CFDictionary)
        }
        guard status==errSecSuccess else {throw FeedError.keychain}
    }
    static func remove() throws {
        let status=SecItemDelete(query as CFDictionary)
        guard status==errSecSuccess || status==errSecItemNotFound else {throw FeedError.keychain}
    }
}

// One ephemeral session per request. Stop at the headers, never import node data.
final class FeedReader:NSObject,URLSessionDataDelegate,@unchecked Sendable {
    private var answer:Result<Traffic,FeedError> = .failure(.network)
    private let done=DispatchSemaphore(value:0)
    static func checked(_ text:String)throws -> URL {
        guard text.utf8.count<=8192, !text.contains("\\"),text.rangeOfCharacter(from:.whitespacesAndNewlines)==nil,
              let url=URL(string:text),url.scheme?.lowercased()=="https",let host=url.host,!host.isEmpty,
              url.user==nil,url.password==nil else {throw FeedError.address}
        return url
    }
    static func fetch(_ text:String)throws -> Traffic {
        let url=try checked(text)
        return try FeedReader().request(url)
    }
    fileprivate func request(_ url:URL)throws -> Traffic {
        let config=URLSessionConfiguration.ephemeral
        config.urlCache=nil
        config.httpShouldSetCookies=false
        config.urlCredentialStorage=nil
        config.timeoutIntervalForRequest=12
        config.timeoutIntervalForResource=18
        let session=URLSession(configuration:config,delegate:self,delegateQueue:nil)
        defer {session.invalidateAndCancel()}
        var req=URLRequest(url:url)
        req.setValue("VPNBar/0.2.0",forHTTPHeaderField:"User-Agent")
        session.dataTask(with:req).resume()
        guard done.wait(timeout:.now()+20) == .success else {throw FeedError.network}
        return try answer.get()
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void){
        completionHandler(nil)
    }
    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive response:URLResponse,completionHandler:@escaping (URLSession.ResponseDisposition)->Void){
        if let r=response as? HTTPURLResponse {
            do {answer = .success(try Traffic.parse(r))}
            catch {answer = .failure(error as? FeedError ?? .network)}
        }
        completionHandler(.cancel)
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?){done.signal()}
}
