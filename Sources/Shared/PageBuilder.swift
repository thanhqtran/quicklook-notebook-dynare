import Foundation

/// Builds a self-contained HTML page (all JS/CSS/fonts inlined) that renders a
/// Jupyter notebook or a Dynare .mod file. No network or file access is needed at view time.
enum PageBuilder {
    enum Kind: String { case notebook, text, binary }

    static func build(fileURL: URL, resources: URL) throws -> String {
        let data = try Data(contentsOf: fileURL)
        let ext = fileURL.pathExtension.lowercased()
        var kind: Kind = ext == "ipynb" ? .notebook : .text
        var encoding = ""
        var text = ""

        if kind == .text && looksBinary(data) {
            kind = .binary
        } else if let s = String(data: data, encoding: .utf8) {
            text = s
        } else if let s = String(data: data, encoding: .windowsCP1252) {
            text = s; encoding = "Windows-1252"
        } else {
            text = String(decoding: data, as: UTF8.self); encoding = "UTF-8 (lossy)"
        }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }

        let lang: String = {
            switch ext {
            case "mod", "dyn", "inc": return "dynare"
            case "m": return looksLikeObjectiveC(text) ? "objectivec" : "matlab"
            default: return "plaintext"
            }
        }()
        let meta: [String: String] = [
            "kind": kind.rawValue, "name": fileURL.lastPathComponent, "lang": lang, "encoding": encoding,
        ]

        func res(_ name: String) -> String {
            (try? String(contentsOf: resources.appendingPathComponent(name), encoding: .utf8)) ?? ""
        }
        func script(_ name: String) -> String { "<script>\(res(name))</script>\n" }

        var html = """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; font-src data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'">
        <meta name="color-scheme" content="light dark">
        <title>\(escapeHTML(fileURL.lastPathComponent))</title>
        <style>\(res("katex.inline.css"))</style>
        <style media="(prefers-color-scheme: light)">\(res("hl-light.css"))</style>
        <style media="(prefers-color-scheme: dark)">\(res("hl-dark.css"))</style>
        <style>\(res("viewer.css"))</style>
        </head><body><div id="root"></div>
        <script id="meta" type="application/json">\(jsonLiteral(meta))</script>
        <script id="data" type="application/json">\(jsonLiteral(text))</script>

        """
        if kind == .notebook { html += script("marked.min.js") + script("katex.min.js") }
        html += script("highlight.min.js")
        for l in ["matlab", "julia", "stata"] { html += script("hl-\(l).min.js") }
        html += script("viewer.js")
        html += "</body></html>\n"
        return html
    }

    /// `.m` is shared by MATLAB and Objective-C; Objective-C files almost always use these directives.
    static func looksLikeObjectiveC(_ text: String) -> Bool {
        text.range(of: #"(?m)^\s*(#import|#include|@interface|@implementation|@protocol|@property)\b"#,
                   options: .regularExpression) != nil
    }

    /// Text containing NUL bytes in its first 8 KB is treated as binary
    /// (e.g. gfortran .mod module files or tracker music .mod files).
    static func looksBinary(_ data: Data) -> Bool {
        data.prefix(8192).contains(0)
    }

    /// JSON-encodes a value so it can sit safely inside a <script> element.
    static func jsonLiteral(_ value: Any) -> String {
        let obj: Any = value is String ? [value] : value
        guard let d = try? JSONSerialization.data(withJSONObject: obj, options: [.fragmentsAllowed]),
              var s = String(data: d, encoding: .utf8) else { return "null" }
        if value is String { s = String(s.dropFirst().dropLast()) }   // unwrap the [ ]
        return s.replacingOccurrences(of: "<", with: "\\u003c")
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }

    static func escapeHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
