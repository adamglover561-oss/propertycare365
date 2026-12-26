import UIKit
import WebKit
@main class QA: UIResponder, UIApplicationDelegate {
 var window:UIWindow?
 var web:WKWebView!
 var queue=["domestic","cornwall","software"]
 var tries=0
 var out=""
 func application(_ application:UIApplication,didFinishLaunchingWithOptions opts:[UIApplication.LaunchOptionsKey:Any]?=nil)->Bool {
 let w=UIWindow(frame:UIScreen.main.bounds);window=w
 let vc=UIViewController();w.rootViewController=vc;w.makeKeyAndVisible()
 web=WKWebView(frame:w.bounds);vc.view.addSubview(web);next();return true
 }
 func next(){
 guard !queue.isEmpty else {return}
 tries=0
 let url=Bundle.main.url(forResource:queue.first!,withExtension:"html")!
 web.loadFileURL(url,allowingReadAccessTo:url.deletingLastPathComponent())
 poll()
 }
 func poll(){
 DispatchQueue.main.asyncAfter(deadline:.now()+1) {
 self.web.evaluateJavaScript("window.testResult || ''"){v,e in
 self.tries+=1
 let res=v as? String ?? ""
 if res.hasPrefix("PASS "+self.queue.first!+" ") || res.hasPrefix("FAIL") || self.tries>14 {
 self.out+=self.queue.removeFirst()+" "+(res.isEmpty ? "FAIL timeout":res)+"\n"
 let file=FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("result.txt")
 try! self.out.write(to:file,atomically:true,encoding:.utf8)
 self.next()
 } else {self.poll()}
 }
 }
 }
}
