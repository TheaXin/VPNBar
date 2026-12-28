import Foundation
for country in ["HK","MO","TW","US"] {precondition(PolicyMode.auto.pick(country:country,proxy:"P")=="DIRECT")}
precondition(PolicyMode.auto.pick(country:"CN",proxy:"P")=="P")
precondition(PolicyMode.auto.pick(country:nil,proxy:"P")==nil)
precondition(PolicyMode.auto.pick(country:"XX",proxy:"P")==nil)
precondition(PolicyMode.proxy.pick(country:"HK",proxy:"P")=="P")
precondition(PolicyMode.direct.pick(country:"CN",proxy:"P")=="DIRECT")
let local=LocalController(port:UInt16(CommandLine.arguments[1])!,token:"fixture")
Task { @MainActor in
 do {
    let groups=try await local.selectors()
    precondition(groups.count==1 && groups[0].name=="普通 / Web" && groups[0].proxies==["P","B"])
    var state=Lease(port:local.port,group:groups[0].name,original:"P",proxy:"B",expected:"P")
    var history=[Lease]()
    try await state.apply("DIRECT",api:local){history.append($0)}
    precondition(history.first?.pending=="DIRECT" && state.expected=="DIRECT")
    try await state.apply("B",api:local){history.append($0)}
    try await state.apply("P",api:local){history.append($0)}
    let stable=try await local.group(state.group)
    precondition(stable.current=="P")
    try await local.write(state.group,"DIRECT")
    do {try await state.apply("B",api:local){_ in};fatalError("external change ignored")}
    catch ChangeError.changed {}
    print("Modes, selector, verification, recovery and external changes OK")
    exit(0)
 } catch {print(error);exit(1)}
}
dispatchMain()
