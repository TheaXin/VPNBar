for bad in ["https://u:p@example.org","http://host","file:///tmp/x","ss://node","not a link","https://"] {
 precondition((try? FeedReader.checked(bad)) == nil)
}
precondition((try? FeedReader.checked("https://example.org/sub?token=mock")) != nil)
let port=UInt16(CommandLine.arguments[1])!
for n in 0..<Int(CommandLine.arguments[2])! {
 do {
  let v=try FeedReader().request(URL(string:"http://127.0.0.1:\(port)/\(n)")!)
  print("\(v.used)/\(v.total)")
 } catch {
  let e=error as! FeedError
  print(String(describing:e))
 }
}
