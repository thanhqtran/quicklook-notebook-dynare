// snapshot <in.html> <out.png> [width] [dark]  — renders a page in WKWebView and saves a full-height PNG.
import Cocoa
import WebKit

let args = CommandLine.arguments
let width = args.count > 3 ? Double(args[3])! : 1000
let app = NSApplication.shared
if args.count > 4 { app.appearance = NSAppearance(named: .darkAqua) }
final class D: NSObject, WKNavigationDelegate {
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            w.evaluateJavaScript("document.documentElement.scrollHeight") { h, _ in
                let height = min((h as? Double) ?? 800, 16000)
                w.setFrameSize(NSSize(width: width, height: height))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    let cfg = WKSnapshotConfiguration(); cfg.rect = NSRect(x: 0, y: 0, width: width, height: height)
                    w.takeSnapshot(with: cfg) { img, err in
                        guard let img, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { print(err as Any); exit(1) }
                        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
                        print("snapshot \(Int(width))x\(Int(height))"); exit(0)
                    }
                }
            }
        }
    }
}
let d = D()
let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
let wv = WKWebView(frame: win.contentView!.bounds)
if args.count > 4 { wv.appearance = NSAppearance(named: .darkAqua) }
win.contentView = wv
wv.navigationDelegate = d
wv.loadHTMLString(try! String(contentsOfFile: args[1], encoding: .utf8), baseURL: nil)
app.run()
