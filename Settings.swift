import AppKit

final class Settings:NSObject,NSTextFieldDelegate,NSWindowDelegate {
    let window=NSWindow(contentRect:NSRect(x:0,y:0,width:428,height:320),styleMask:[.titled,.closable],backing:.buffered,defer:false)
    let source=NSPopUpButton()
    let day=NSPopUpButton()
    let link=NSSecureTextField()
    let note=NSTextField(wrappingLabelWithString:"")
    let paste=NSButton()
    let verify=NSButton()
    let save=NSButton()
    let forget=NSButton()
    var reading=false
    var generation=0
    var preview:Traffic?
    var apply:((String,Int,Traffic?)->Void)?
    var current:String=""
    var priorDay=1
    override init(){
        super.init()
        window.isReleasedWhenClosed=false
        window.title=tr("VPNBar · 流量来源","VPNBar · Data source")
        window.delegate=self
        let view=window.contentView!
        func add(_ v:NSView,_ x:Int,_ y:Int,_ w:Int,_ h:Int){
            v.frame=NSRect(x:x,y:y,width:w,height:h);view.addSubview(v)
        }
        func button(_ b:NSButton,_ name:String,_ action:Selector,_ x:Int,_ y:Int,_ w:Int){
            b.title=name;b.bezelStyle = .rounded;b.target=self;b.action=action;add(b,x,y,w,32)
        }
        add(NSTextField(labelWithString:tr("用量来源","Source")),22,276,76,19)
        source.addItems(withTitles:[tr("HTTPS 订阅链接","HTTPS subscription"),tr("速云官网（Ego）","Suyun (Ego)")])
        source.target=self;source.action=#selector(change)
        add(source,113,272,295,27)
        link.placeholderString=tr("粘贴服务商提供的 HTTPS 订阅链接","Paste your provider’s HTTPS subscription URL")
        link.delegate=self
        add(link,22,227,305,25)
        button(paste,tr("粘贴","Paste"),#selector(pasteLink),332,224,77)
        add(NSTextField(labelWithString:tr("每月重置日","Reset day")),22,186,85,19)
        day.addItems(withTitles:(1...31).map{tr("每月 \($0) 日","Day \($0)")})
        add(day,113,181,130,27)
        let hint=NSTextField(labelWithString:tr("短月按最后一天重置","Last day in short months"))
        hint.font = .systemFont(ofSize:12);hint.textColor = .secondaryLabelColor
        add(hint,254,185,160,19)
        note.maximumNumberOfLines=4
        add(note,23,86,382,78)
        button(forget,tr("移除订阅","Remove"),#selector(removeFeed),14,18,96)
        button(verify,tr("验证链接","Verify"),#selector(check),208,18,100)
        button(save,tr("保存","Save"),#selector(commit),310,18,99)
        save.keyEquivalent="\r"
        window.center()
    }
    func show(_ mode:String,_ reset:Int){
        if !window.isVisible {
            current=mode;priorDay=reset
            source.selectItem(at:mode=="web" ? 1 : 0)
            change()
        }
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
        if source.indexOfSelectedItem==0 {window.makeFirstResponder(link)}
    }
    func windowWillClose(_ notification:Notification){
        generation+=1;link.stringValue="";preview=nil;reading=false
    }
    func update(){
        let web=source.indexOfSelectedItem==1
        if current.isEmpty && !web {
            window.title = link.stringValue.isEmpty ? tr("1/3 · 粘贴订阅链接","1/3 · Paste subscription URL") :
                (preview == nil ? tr("2/3 · 选择重置日并验证","2/3 · Set reset day and verify") : tr("3/3 · 核对用量并保存","3/3 · Review usage and save"))
        } else { window.title=tr("VPNBar · 流量来源","VPNBar · Data source") }
        link.isEnabled = !web && !reading
        paste.isEnabled=link.isEnabled
        verify.isEnabled=link.isEnabled && !link.stringValue.isEmpty
        save.isEnabled = !reading && (web || preview != nil || (current=="feed" && link.stringValue.isEmpty))
        forget.isHidden=current != "feed"
        forget.isEnabled = !reading
        day.isEnabled = !web
        source.isEnabled = !reading
    }
    @objc func change(){
        preview=nil;link.stringValue=""
        let web=source.indexOfSelectedItem==1
        day.selectItem(at:web ? 16 : (current=="feed" ? priorDay-1 : 0))
        note.stringValue=web ? tr("使用 ego lite 的速云登录状态，每 10 分钟刷新。按香港时间每月 17 日重置。切换到速云会移除原订阅链接。","Uses your ego lite session. Refreshes every 10 minutes and resets on the 17th in Hong Kong time. Switching removes the saved subscription.") : (current=="feed" ? tr("已保存订阅。留空可只修改重置日。替换链接前请先验证。","Leave the field empty to change just the reset day. Verify any replacement URL first.") : tr("链接相当于密码，请只使用可信服务商的地址。验证时向该地址请求流量信息，保存后存入本机钥匙串。请按套餐选择重置日。","Keep this URL private. Verify contacts your provider. Save stores the URL in Keychain. Choose your billing reset day."))
        update()
    }
    func controlTextDidChange(_ obj:Notification){edited()}
    func edited(){
        preview=nil
        note.stringValue=tr("验证通过后可保存。按本地时区统计，每 10 分钟刷新。","Verify before saving. Uses local time and updates every 10 minutes.")
        update()
    }
    @objc func pasteLink(){
        link.stringValue=NSPasteboard.general.string(forType:.string) ?? ""
        edited()
    }
    @objc func check(){
        let text=link.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        link.stringValue=text;preview=nil
        guard let url=try? FeedReader.checked(text) else {note.stringValue=FeedError.address.message;update();return}
        reading=true;generation+=1
        let token=generation
        note.stringValue=tr("正在验证订阅…","Verifying…");update()
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result{try FeedReader.fetch(text)}
            DispatchQueue.main.async {
                guard self.generation==token else{return}
                self.reading=false
                switch result {
                case .success(let v):
                    self.preview=v
                    self.note.stringValue=String(format:tr("验证成功 · %@\n已用 %.2f GB，共 %.2f GB。请确认重置日后保存。","Verified · %@\nUsed %.2f GB of %.2f GB. Confirm your reset day and save."),url.host ?? "",Double(v.used)/1073741824,Double(v.total)/1073741824)
                case .failure(let error):self.note.stringValue=(error as? FeedError ?? .network).message
                }
                self.update()
            }
        }
    }
    func confirmRemoval()->Bool{
        let alert=NSAlert()
        alert.messageText=tr("从本机钥匙串移除当前订阅？","Remove this subscription from Keychain?")
        alert.informativeText=tr("不会取消服务商的套餐。再次使用需要重新粘贴链接。","Your plan remains active. You will need the URL to add it again.")
        alert.addButton(withTitle:tr("移除","Remove"));alert.addButton(withTitle:tr("取消","Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }
    @objc func removeFeed(){
        guard confirmRemoval() else{return}
        do {try Vault.remove();apply?("",1,nil);window.close()}
        catch {note.stringValue=FeedError.keychain.message}
    }
    @objc func commit(){
        guard save.isEnabled else{return}
        let web=source.indexOfSelectedItem==1
        do {
            if web && current=="feed" {
                guard confirmRemoval() else{return}
                try Vault.remove()
            } else if !web && preview != nil {
                try Vault.save(link.stringValue)
            }
            apply?(web ? "web" : "feed",day.indexOfSelectedItem+1,preview)
            window.close()
        } catch {note.stringValue=FeedError.keychain.message}
    }
}

func tr(_ zh:String,_ en:String) -> String {
    (Locale.preferredLanguages.first ?? "en").hasPrefix("zh") ? zh : en
}

extension FeedError {
    var message:String {
        let english:String
        switch self {
        case .address: english="Enter a complete HTTPS subscription URL without a username."
        case .denied: english="Access denied. Check the link and provider restrictions."
        case .redirect: english="Use the final HTTPS URL. Redirects are disabled."
        case .missing: english="The provider did not return Subscription-Userinfo."
        case .incomplete: english="Upload, download or total is missing."
        case .invalid: english="Invalid usage information. Contact the provider."
        case .unlimited: english="A finite, nonzero quota is required."
        case .network: english="Connection failed. Check your network and retry."
        case .limit: english="Too many requests. Please try later."
        case .keychain: english="Unlock Keychain or save the subscription again."
        }
        return tr(rawValue,english)
    }
}
