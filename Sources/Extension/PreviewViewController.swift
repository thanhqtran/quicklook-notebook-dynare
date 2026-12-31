import Cocoa
import Quartz
@preconcurrency import WebKit

#if DEBUG_SNAPSHOT
func dlog(_ m: String) {
    let u = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("debug.log")
    let line = "\(Date()) \(m)\n"
    if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
    else { try? line.write(to: u, atomically: true, encoding: .utf8) }
}
#else
@inline(__always) func dlog(_ m: @autoclosure () -> String) {}
#endif

@objc(PreviewViewController)
final class PreviewViewController: NSViewController, QLPreviewingController, WKNavigationDelegate {
    private var webView: WKWebView!
    private var pending: ((Error?) -> Void)?

    override var nibName: NSNib.Name? { nil }

    override func loadView() {
        let config = WKWebViewConfiguration()
        config.suppressesIncrementalRendering = true
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 960, height: 800), configuration: config)
        webView.navigationDelegate = self
        webView.autoresizingMask = [.width, .height]
        view = webView
        preferredContentSize = NSSize(width: 960, height: 800)
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        dlog("prepare \(url.lastPathComponent)")
        do {
            let resources = Bundle(for: PreviewViewController.self).resourceURL!
            let html = try PageBuilder.build(fileURL: url, resources: resources)
            dlog("html built \(html.utf8.count) bytes")
            pending = handler
            webView.loadHTMLString(html, baseURL: nil)
            // Never leave Quick Look waiting if WebKit is slow to report back.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.finish(nil) }
        } catch {
            dlog("build error \(error)")
            handler(error)
        }
    }

    private func finish(_ error: Error?) {
        dlog("finish error=\(String(describing: error)) pending=\(pending != nil)")
        guard let h = pending else { return }
        pending = nil
        h(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { dlog("WebContent process terminated") }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        dlog("didFinish")
        finish(nil)
        #if DEBUG_SNAPSHOT
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            webView.takeSnapshot(with: nil) { img, _ in
                dlog("snapshot img=\(img != nil) dir=\(NSTemporaryDirectory())")
                guard let tiff = img?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                      let png = rep.representation(using: .png, properties: [:]) else { return }
                try? png.write(to: URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("last-preview.png"))
            }
        }
        #endif
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(error) }

    // Links clicked inside the preview open in the default browser instead of replacing the preview.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.navigationType == .linkActivated, let u = action.request.url, u.scheme != "about" {
            NSWorkspace.shared.open(u)
            decisionHandler(.cancel)
        } else {
            decisionHandler(.allow)
        }
    }
}
