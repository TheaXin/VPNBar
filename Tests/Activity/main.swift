import Foundation
func flow(_ id:String,_ app:String,_ path:PathKind,_ up:Double,_ down:Double)->Flow {
    Flow(id:id,app:app,host:"example.org",path:path,upload:up,download:down)
}
var meter=Meter()
let a=flow("a","Alpha",.proxy,2,8)
let b=flow("b","Beta",.proxy,5,12)
let c=flow("c","Alpha",.direct,10,10)
meter.ingest([a,b,c],time:10)
precondition(meter.ranking(.proxy,session:false).map{$0.id}==["Beta","Alpha"])
precondition(meter.ranking(.proxy,session:true).isEmpty)
meter.ingest([flow("a","Alpha",.proxy,5,15),b,c,flow("d","Alpha",.proxy,4,6)],time:12)
precondition(meter.rates[.proxy]==10)
precondition(meter.ranking(.proxy,session:true).first?.bytes==20)
precondition(meter.ranking(.proxy,session:false).first?.bytes==30)
precondition(meter.ranking(.direct,session:false).first?.bytes==20)
meter.ingest([a],time:14)
precondition(meter.ranking(.proxy,session:true).first?.bytes==20)
meter.gap()
meter.ingest([b],time:16)
precondition(meter.ranking(.proxy,session:true).count==1 && meter.rates.isEmpty)
let raw="""
tcp4 0 0 127.0.0.1.60000 127.0.0.1.7897 ESTABLISHED 1 488 1 1 Python:45 0
tcp4 0 0 127.0.0.1.59000 127.0.0.1.50000 ESTABLISHED 1 488 1 1 Google Chrome Helper:2000000000 0
tcp4 0 0 127.0.0.1.50000 127.0.0.1.59000 ESTABLISHED 488 1 1 1 Python:45 0
"""
let data=Data(#"{"connections":[{"id":"1","upload":3,"download":4,"metadata":{"process":"Python","sourceIP":"127.0.0.1","sourcePort":60000,"network":"tcp","inboundPort":"7897"},"chains":["US"]},{"id":"2","upload":3,"download":4,"metadata":{},"chains":["DIRECT"]},{"id":"3","upload":3,"download":4,"metadata":{},"chains":[]}]}"#.utf8)
let rows=try Snapshot.decode(data){RelayIndex(raw)}
precondition(rows[0].app=="Google Chrome" && rows[0].estimated)
precondition(rows[1].path == .direct && rows[2].path == .unknown)
let ambiguous=try Snapshot.decode(data){RelayIndex(raw+"\n"+raw)}
precondition(!ambiguous[0].estimated)
precondition((try? Snapshot.decode(Data("{}".utf8)))==nil)
print("Activity tests OK")
if let value=CommandLine.arguments.last,let port=UInt16(value) {
 Task {
  do {
   let flows=try await LocalAPI().read(port:port,token:"")
   var test=Meter()
   test.ingest(flows,time:0)
   print("Live:",flows.count,"estimated:",flows.filter{$0.estimated}.count)
   print(test.ranking(.proxy,session:false).prefix(8).map{($0.id,Int($0.bytes))})
   exit(0)
  } catch {print(error);exit(1)}
 }
 dispatchMain()
}

let helpers = Data(#"{"connections":[{"id":"a","upload":1,"download":2,"metadata":{"process":"Slack Helper (Renderer)"}},{"id":"b","upload":1,"download":2,"metadata":{"processPath":"/usr/local/bin/client"}},{"id":"c","upload":1,"download":2,"metadata":{"process":"Helper","processPath":"/Applications/Zoom.app/Contents/Helper.app/Contents/MacOS/Helper"}}]}"#.utf8)
let names = try Snapshot.decode(helpers).map{$0.app}
precondition(names == ["Slack","client","Zoom"])
let pythonRows = try Snapshot.decode(data){RelayIndex(raw.replacingOccurrences(of:"Python:",with:"python3.12:"))}
precondition(pythonRows.first?.estimated==true)
