import Foundation

/// Builds a self-contained HTML page (all JS/CSS/fonts inlined) that renders a Jupyter notebook,
/// a Markdown document, a CSV table, or any source/text file with syntax highlighting.
/// No network or file access is needed at view time.
enum PageBuilder {
    enum Kind: String { case notebook, markdown, table, text, binary, spss, eviews, message }

    /// Files bigger than this are cut off (Quick Look would otherwise hang on huge logs or CSVs).
    static let maxBytes = 4 * 1024 * 1024

    /// File extension → highlight.js language (plus "dynare", defined in viewer.js).
    static let languages: [String: String] = [
        "mod": "dynare", "dyn": "dynare", "inc": "dynare", "model": "iris",
        "prg": "eviews", "sps": "spss", "sbs": "vbnet", "dat": "plaintext",
        "py": "python", "pyw": "python", "pyi": "python",
        "r": "r", "rprofile": "r",
        "jl": "julia",
        "do": "stata", "ado": "stata", "doh": "stata",
        "tex": "latex", "sty": "latex", "cls": "latex", "bib": "latex", "bst": "latex", "ltx": "latex", "dtx": "latex",
        "f": "fortran", "for": "fortran", "f77": "fortran", "f90": "fortran", "f95": "fortran", "f03": "fortran", "f08": "fortran",
        "sh": "bash", "bash": "bash", "zsh": "bash", "command": "bash",
        "c": "c", "h": "c", "cpp": "cpp", "cc": "cpp", "cxx": "cpp", "hpp": "cpp", "hh": "cpp",
        "mm": "objectivec", "swift": "swift", "go": "go", "rs": "rust", "java": "java", "kt": "kotlin", "kts": "kotlin",
        "scala": "scala", "sc": "scala", "hs": "haskell", "dart": "dart", "ex": "elixir", "exs": "elixir",
        "clj": "clojure", "cljs": "clojure", "groovy": "groovy", "gradle": "gradle", "nix": "nix", "erl": "erlang",
        "proto": "protobuf", "graphql": "graphql", "gql": "graphql", "bat": "dos", "cmd": "dos",
        "ps1": "powershell", "psm1": "powershell", "vim": "vim", "sas": "sas", "dockerfile": "dockerfile",
        "cmake": "cmake", "vue": "xml", "svelte": "xml", "zig": "rust", "fish": "bash",
        "js": "javascript", "mjs": "javascript", "cjs": "javascript", "jsx": "javascript", "tsx": "typescript",
        "rb": "ruby", "pl": "perl", "pm": "perl", "lua": "lua", "php": "php", "cs": "csharp", "sql": "sql",
        "json": "json", "geojson": "json", "json5": "json", "jsonc": "json", "jsonl": "json", "yaml": "yaml", "yml": "yaml", "cff": "yaml",
        "toml": "ini", "ini": "ini", "cfg": "ini", "conf": "ini", "properties": "ini", "env": "ini",
        "editorconfig": "ini", "gitattributes": "ini", "tf": "ini", "tfvars": "ini", "hcl": "ini",
        "xml": "xml", "plist": "xml", "svg": "xml", "html": "xml", "htm": "xml",
        "css": "css", "scss": "scss", "less": "less", "diff": "diff", "patch": "diff",
        "makefile": "makefile", "mk": "makefile",
    ]
    static let markdownExts: Set<String> = ["md", "markdown", "mdown", "mkd", "rmd", "qmd"]
    static let tableExts: [String: String] = ["csv": ",", "tsv": "\t", "tab": "\t"]

    static let spssExts: Set<String> = ["sav", "zsav"]
    static let eviewsExts: Set<String> = ["wf1", "wf2"]

    static func build(fileURL: URL, resources: URL) throws -> String {
        let ext = fileURL.pathExtension.lowercased()
        if spssExts.contains(ext) || eviewsExts.contains(ext) {
            var meta: [String: Any] = ["name": fileURL.lastPathComponent, "ext": ext]
            var payload = ""
            do {
                let parsed = spssExts.contains(ext) ? try SPSSReader.read(fileURL) : try EViewsReader.read(fileURL)
                meta["kind"] = parsed["kind"]
                let d = try JSONSerialization.data(withJSONObject: parsed)
                payload = String(decoding: d, as: UTF8.self)
            } catch {
                meta["kind"] = Kind.message.rawValue
                meta["title"] = "\(fileURL.lastPathComponent) can't be previewed"
                payload = error.localizedDescription
            }
            return page(name: fileURL.lastPathComponent, meta: meta, payload: payload, resources: resources,
                        styles: [], scripts: [])
        }
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var data = try handle.read(upToCount: maxBytes + 1) ?? Data()
        let truncated = data.count > maxBytes
        if truncated { data = data.prefix(maxBytes) }

        let name = fileURL.lastPathComponent
        let baseName = name.lowercased()
        var kind: Kind
        if ext == "ipynb" { kind = .notebook }
        else if markdownExts.contains(ext) { kind = .markdown }
        else if tableExts[ext] != nil { kind = .table }
        else { kind = .text }

        var encoding = ""
        var text = ""
        if kind != .notebook && looksBinary(data) {
            kind = .binary
        } else if let s = String(data: data, encoding: .utf8) {
            text = s
        } else if truncated, let s = String(data: trimToUTF8Boundary(data), encoding: .utf8) {
            text = s   // the cut fell inside a multi-byte character
        } else if let s = String(data: data, encoding: .windowsCP1252) {
            text = s; encoding = "Windows-1252"
        } else {
            text = String(decoding: data, as: UTF8.self); encoding = "UTF-8 (lossy)"
        }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        if truncated && kind == .notebook { kind = .text }   // a cut-off notebook is no longer valid JSON

        let lang: String = {
            if ext == "m" { return looksLikeObjectiveC(text) ? "objectivec" : "matlab" }
            if ext == "ipynb" { return "json" }
            if let l = languages[ext] { return l }
            if ["makefile", "gnumakefile"].contains(baseName) { return "makefile" }
            if baseName == "dockerfile" || baseName.hasPrefix("dockerfile.") { return "dockerfile" }
            if baseName == "cmakelists.txt" { return "cmake" }
            if ["gemfile", "rakefile", "podfile", "vagrantfile", "brewfile"].contains(baseName) { return "ruby" }
            if [".env", ".editorconfig", ".gitconfig", ".npmrc"].contains(baseName) || baseName.hasPrefix(".env.") { return "ini" }
            if [".rprofile", ".renviron"].contains(baseName) { return "r" }
            if [".zshrc", ".bashrc", ".bash_profile", ".zprofile", ".profile"].contains(baseName) { return "bash" }
            if text.hasPrefix("#!") {
                let first = text.prefix(while: { $0 != "\n" })
                if first.contains("python") { return "python" }
                if first.contains("Rscript") { return "r" }
                if first.contains("julia") { return "julia" }
                if first.contains("sh") { return "bash" }
            }
            return "plaintext"
        }()

        let meta: [String: Any] = [
            "kind": kind.rawValue, "name": name, "ext": ext, "lang": lang, "encoding": encoding,
            "truncated": truncated, "maxMB": maxBytes / (1024 * 1024),
            "delimiter": tableExts[ext] ?? ",",
        ]

        var styles: [String] = []
        var scripts: [String] = []
        if kind == .notebook || kind == .markdown { styles.append("katex.inline.css"); scripts += ["marked.min.js", "katex.min.js"] }
        if kind != .table && kind != .binary {
            scripts.append("highlight.min.js")
            let extras = extraLanguages(in: resources)
            scripts += (kind == .text ? extras.filter { $0 == lang } : extras).map { "hl-\($0).min.js" }
        }
        return page(name: name, meta: meta, payload: text, resources: resources, styles: styles, scripts: scripts)
    }

    /// Assembles the self-contained page: inlined CSS/JS, the metadata and the payload as JSON.
    static func page(name: String, meta: [String: Any], payload: String, resources: URL,
                     styles: [String], scripts: [String]) -> String {
        func res(_ file: String) -> String {
            (try? String(contentsOf: resources.appendingPathComponent(file), encoding: .utf8)) ?? ""
        }
        var html = """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; font-src data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'">
        <meta name="color-scheme" content="light dark">
        <title>\(escapeHTML(name))</title>

        """
        for s in styles { html += "<style>\(res(s))</style>\n" }
        html += """
        <style media="(prefers-color-scheme: light)">\(res("hl-light.css"))</style>
        <style media="(prefers-color-scheme: dark)">\(res("hl-dark.css"))</style>
        <style>\(res("viewer.css"))</style>
        </head><body><div id="root"></div>
        <script id="meta" type="application/json">\(jsonLiteral(meta))</script>
        <script id="data" type="application/json">\(jsonLiteral(payload))</script>

        """
        for s in scripts { html += "<script>\(res(s))</script>\n" }
        html += "<script>\(res("viewer.js"))</script>\n</body></html>\n"
        return html
    }

    /// Highlighters bundled as Resources/hl-<language>.min.js (the core bundle lacks them).
    static func extraLanguages(in resources: URL) -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: resources.path)) ?? []
        return files.filter { $0.hasPrefix("hl-") && $0.hasSuffix(".min.js") }
            .map { String($0.dropFirst(3).dropLast(7)) }.sorted()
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

    /// Drops a partial UTF-8 sequence left at the end of a truncated buffer.
    static func trimToUTF8Boundary(_ data: Data) -> Data {
        var end = data.count
        var back = 0
        while end > 0 && back < 4 && (data[data.startIndex + end - 1] & 0xC0) == 0x80 { end -= 1; back += 1 }
        if end > 0 && data[data.startIndex + end - 1] >= 0xC0 { end -= 1 }
        return data.prefix(end)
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
