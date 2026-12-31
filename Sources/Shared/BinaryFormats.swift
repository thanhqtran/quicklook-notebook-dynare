import Foundation
import Compression

/// Readers for binary statistics files. Each returns a JSON-ready dictionary that viewer.js renders.

struct FormatError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Bounds-checked little/big-endian reader over a (memory-mapped) Data.
struct ByteReader {
    let data: Data
    var pos = 0
    var bigEndian = false
    init(_ data: Data) { self.data = data }

    var remaining: Int { data.count - pos }

    mutating func bytes(_ n: Int) throws -> Data {
        guard n >= 0, pos + n <= data.count else { throw FormatError("Unexpected end of file") }
        let start = data.startIndex + pos
        pos += n
        return data[start ..< start + n]
    }
    mutating func skip(_ n: Int) throws { _ = try bytes(n) }
    mutating func u8() throws -> UInt8 { try bytes(1).first! }
    mutating func i32() throws -> Int {
        let v = try bytes(4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        return Int(Int32(bitPattern: bigEndian ? v.byteSwapped : v))
    }
    mutating func i64() throws -> Int {
        let v = try bytes(8).withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) }
        return Int(Int64(bitPattern: bigEndian ? v.byteSwapped : v))
    }
    mutating func f64() throws -> Double {
        try double(from: bytes(8))
    }
    func double(from b: Data) -> Double {
        let v = b.withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) }
        return Double(bitPattern: bigEndian ? v.byteSwapped : v)
    }
}

private func json(_ v: Double?) -> Any {
    guard let v, v.isFinite else { return NSNull() }
    return v
}

// MARK: - SPSS system files (.sav, .zsav)
// Format reference: the PSPP manual, "System File Format".

enum SPSSReader {
    static let maxRows = 200
    static let maxColumns = 400

    private struct Variable {
        var name: Data
        var label: Data?
        var width: Int           // 0 = numeric, otherwise string width in bytes
        var format: Int
        var firstSegment: Int
        var valueLabels: [(Data, Data)] = []
    }

    private enum Segment { case number(Double), bytes(Data), spaces, sysmis }

    static func read(_ url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        var r = ByteReader(data)
        let magic = String(decoding: try r.bytes(4), as: UTF8.self)
        guard magic == "$FL2" || magic == "$FL3" else { throw FormatError("This is not an SPSS system file.") }
        let product = try r.bytes(60)
        let layout = data.count >= 68 ? data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 64, as: UInt32.self) } : 2
        r.bigEndian = !(layout == 2 || layout == 3)
        _ = try r.i32()                       // layout code
        _ = try r.i32()                       // nominal case size (may be -1)
        let compression = try r.i32()
        _ = try r.i32()                       // weight variable index
        let caseCount = try r.i32()
        let bias = try r.f64()
        let date = try r.bytes(9), time = try r.bytes(8), fileLabel = try r.bytes(64)
        try r.skip(3)

        var vars: [Variable] = []
        var segmentOwner: [Int: Int] = [:]    // segment index → variable index
        var segmentCount = 0
        var characterCode: Int?
        var encodingName: String?
        var longNames: Data?
        var documents = 0

        records: while true {
            let type = try r.i32()
            switch type {
            case 2:
                let width = try r.i32()
                let hasLabel = try r.i32()
                let missingCount = try r.i32()
                let printFormat = try r.i32()
                _ = try r.i32()               // write format
                let name = try r.bytes(8)
                var label: Data?
                if hasLabel == 1 {
                    let len = try r.i32()
                    label = try r.bytes(len)
                    try r.skip((4 - len % 4) % 4)
                }
                try r.skip(abs(missingCount) * 8)
                if width != -1 {             // -1 marks a continuation of a long string
                    segmentOwner[segmentCount] = vars.count
                    vars.append(Variable(name: name, label: label, width: width, format: printFormat, firstSegment: segmentCount))
                }
                segmentCount += 1
            case 3:
                let count = try r.i32()
                var labels: [(Data, Data)] = []
                for _ in 0 ..< count {
                    let value = try r.bytes(8)
                    let len = Int(try r.u8())
                    let text = try r.bytes(len)
                    try r.skip((8 - (len + 1) % 8) % 8)
                    labels.append((value, text))
                }
                guard try r.i32() == 4 else { throw FormatError("Malformed value labels.") }
                let n = try r.i32()
                for _ in 0 ..< n {
                    if let v = segmentOwner[try r.i32() - 1] { vars[v].valueLabels += labels }
                }
            case 6:
                documents = try r.i32()
                try r.skip(documents * 80)
            case 7:
                let subtype = try r.i32()
                let size = try r.i32()
                let count = try r.i32()
                let payload = try r.bytes(size * count)
                switch subtype {
                case 3 where payload.count >= 32:
                    var p = ByteReader(payload); p.bigEndian = r.bigEndian
                    try p.skip(28); characterCode = try p.i32()
                case 13: longNames = payload
                case 20: encodingName = String(decoding: payload, as: UTF8.self)
                default: break
                }
            case 999:
                _ = try r.i32()
                break records
            default:
                throw FormatError("Unknown record type \(type) in the dictionary.")
            }
        }

        // Text encoding: an explicit name wins, then the Windows code page.
        var encoding = String.Encoding.windowsCP1252
        var encodingLabel = "Windows-1252"
        if let name = encodingName?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)), !name.isEmpty {
            let cf = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            if cf != kCFStringEncodingInvalidId {
                encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf)); encodingLabel = name
            }
        } else if let cc = characterCode {
            if cc == 65001 { encoding = .utf8; encodingLabel = "UTF-8" }
            else if cc > 3 {
                let cf = CFStringConvertWindowsCodepageToEncoding(UInt32(cc))
                if cf != kCFStringEncodingInvalidId {
                    encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf)); encodingLabel = "code page \(cc)"
                }
            }
        }
        func text(_ d: Data?) -> String {
            guard let d else { return "" }
            let s = String(data: d, encoding: encoding) ?? String(decoding: d, as: UTF8.self)
            return s.trimmingCharacters(in: CharacterSet(charactersIn: " \0"))
        }

        var longNameMap: [String: String] = [:]
        if let longNames {
            for pair in text(longNames).split(separator: "\t") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                if kv.count == 2 { longNameMap[String(kv[0]).uppercased()] = String(kv[1]) }
            }
        }
        let names = vars.map { v -> String in
            let short = text(v.name)
            return longNameMap[short.uppercased()] ?? short
        }

        func formatValue(_ value: Double?, format: Int) -> String? {
            guard let value, value.isFinite, value > -Double.greatestFiniteMagnitude else { return nil }
            return formatNumber(value, format: format)
        }

        // Data: plain 8-byte segments, bytecode-compressed, or zlib blocks holding bytecode.
        var stream = data[(data.startIndex + r.pos)...]
        if compression == 2 {
            stream = try inflateZSAV(data, headerAt: r.pos, bigEndian: r.bigEndian)
        }
        var dr = ByteReader(Data(stream)); dr.bigEndian = r.bigEndian
        var commands = [UInt8](); var ci = 8
        func nextSegment() throws -> Segment? {
            if compression == 0 {
                guard dr.remaining >= 8 else { return nil }
                return .bytes(try dr.bytes(8))
            }
            while true {
                if ci >= 8 {
                    guard dr.remaining >= 8 else { return nil }
                    commands = Array(try dr.bytes(8)); ci = 0
                }
                let c = commands[ci]; ci += 1
                switch c {
                case 0: continue
                case 252: return nil
                case 253:
                    guard dr.remaining >= 8 else { return nil }
                    return .bytes(try dr.bytes(8))
                case 254: return .spaces
                case 255: return .sysmis
                default: return .number(Double(c) - bias)
                }
            }
        }

        let shownVars = Array(vars.prefix(maxColumns).enumerated())
        var rows: [[Any]] = []
        caseLoop: while rows.count < maxRows {
            var segments: [Segment] = []
            segments.reserveCapacity(segmentCount)
            for _ in 0 ..< segmentCount {
                guard let s = try nextSegment() else { break caseLoop }
                segments.append(s)
            }
            var row: [Any] = []
            for (_, v) in shownVars {
                if v.width == 0 {
                    let number: Double?
                    switch segments[v.firstSegment] {
                    case .number(let x): number = x
                    case .bytes(let b): number = dr.double(from: b)
                    case .spaces, .sysmis: number = nil
                    }
                    row.append(formatValue(number, format: v.format) ?? NSNull())
                } else {
                    var bytes = Data()
                    let count = (v.width + 7) / 8
                    for k in 0 ..< count where v.firstSegment + k < segments.count {
                        if case .bytes(let b) = segments[v.firstSegment + k] { bytes.append(b) }
                        else { bytes.append(Data(repeating: 0x20, count: 8)) }
                    }
                    row.append(text(bytes.prefix(v.width)))
                }
            }
            rows.append(row)
        }

        let variables: [[String: Any]] = vars.enumerated().map { i, v in
            let labels: [[String]] = v.valueLabels.map { value, label in
                let key = v.width == 0
                    ? (formatValue(dr.double(from: value), format: v.format) ?? "")
                    : text(value)
                return [key, text(label)]
            }
            return [
                "name": names[i], "label": text(v.label),
                "type": v.width == 0 ? "Numeric" : "String",
                "format": formatName(v.format, width: v.width),
                "valueLabels": labels,
            ]
        }

        return [
            "kind": "spss",
            "product": text(product).replacingOccurrences(of: "@(#) ", with: ""),
            "created": [text(date), text(time)].filter { !$0.isEmpty }.joined(separator: " "),
            "fileLabel": text(fileLabel),
            "cases": caseCount,
            "compression": ["none", "bytecode", "zlib"][min(max(compression, 0), 2)],
            "encoding": encodingLabel,
            "variables": variables,
            "columns": shownVars.map { names[$0.offset] },
            "rows": rows,
            "documents": documents,
        ]
    }

    /// .zsav: the data is a series of zlib streams; inflate the first few blocks (enough for the preview).
    private static func inflateZSAV(_ data: Data, headerAt offset: Int, bigEndian: Bool) throws -> Data.SubSequence {
        var h = ByteReader(data); h.bigEndian = bigEndian; h.pos = offset
        _ = try h.i64()                                   // zheader offset
        let trailerOffset = try h.i64()
        _ = try h.i64()                                   // trailer length
        var t = ByteReader(data); t.bigEndian = bigEndian; t.pos = trailerOffset
        _ = try t.i64(); _ = try t.i64()                  // bias, zero
        _ = try t.i32()                                   // block size
        let blocks = try t.i32()
        var out = Data()
        for _ in 0 ..< min(blocks, 4) {
            _ = try t.i64()                               // uncompressed offset
            let compressedOffset = try t.i64()
            let uncompressedSize = try t.i32()
            let compressedSize = try t.i32()
            guard compressedSize > 2, compressedOffset + compressedSize <= data.count else { break }
            // Skip the 2-byte zlib header: Compression's ZLIB codec expects raw deflate.
            let src = data[(data.startIndex + compressedOffset + 2) ..< (data.startIndex + compressedOffset + compressedSize)]
            var dst = Data(count: uncompressedSize)
            let n = dst.withUnsafeMutableBytes { d in
                src.withUnsafeBytes { s in
                    compression_decode_buffer(d.bindMemory(to: UInt8.self).baseAddress!, uncompressedSize,
                                              s.bindMemory(to: UInt8.self).baseAddress!, src.count, nil, COMPRESSION_ZLIB)
                }
            }
            guard n > 0 else { break }
            out.append(dst.prefix(n))
        }
        return out[...]
    }

    private static let formatNames: [Int: String] = [
        1: "A", 2: "AHEX", 3: "COMMA", 4: "DOLLAR", 5: "F", 6: "IB", 7: "PIBHEX", 8: "P", 9: "PIB", 10: "PK", 11: "RB",
        12: "RBHEX", 15: "Z", 16: "N", 17: "E", 20: "DATE", 21: "TIME", 22: "DATETIME", 23: "ADATE", 24: "JDATE",
        25: "DTIME", 26: "WKDAY", 27: "MONTH", 28: "MOYR", 29: "QYR", 30: "WKYR", 31: "PCT", 32: "DOT",
        33: "CCA", 34: "CCB", 35: "CCC", 36: "CCD", 37: "CCE", 38: "EDATE", 39: "SDATE", 40: "MTIME", 41: "YMDHMS",
    ]

    static func formatName(_ f: Int, width: Int) -> String {
        let type = (f >> 16) & 0xff, w = (f >> 8) & 0xff, d = f & 0xff
        let name = formatNames[type] ?? "?"
        if type == 1 { return "A\(width)" }
        return d > 0 ? "\(name)\(w).\(d)" : "\(name)\(w)"
    }

    /// SPSS dates are seconds since 14 October 1582.
    private static let gregorianToUnix: Double = 12_219_379_200
    private static let dateTypes: Set<Int> = [20, 23, 24, 28, 29, 30, 38, 39]
    private static let dateTimeTypes: Set<Int> = [22, 41]
    private static let timeTypes: Set<Int> = [21, 25, 40]

    private static func makeFormatter(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = pattern
        return f
    }
    nonisolated(unsafe) private static let dateFormatter = makeFormatter("yyyy-MM-dd")
    nonisolated(unsafe) private static let dateTimeFormatter = makeFormatter("yyyy-MM-dd HH:mm:ss")

    static func formatNumber(_ v: Double, format: Int) -> String {
        let type = (format >> 16) & 0xff, decimals = min(format & 0xff, 16)
        if dateTypes.contains(type) || dateTimeTypes.contains(type) {
            let date = Date(timeIntervalSince1970: v - gregorianToUnix)
            return (dateTimeTypes.contains(type) ? dateTimeFormatter : dateFormatter).string(from: date)
        }
        if timeTypes.contains(type) {
            let s = Int(v.rounded()); let sign = s < 0 ? "-" : ""; let a = abs(s)
            return String(format: "%@%02d:%02d:%02d", sign, a / 3600, (a % 3600) / 60, a % 60)
        }
        if type == 17 { return String(format: "%.\(max(decimals, 1))E", v) }
        return String(format: "%.\(decimals)f", v)
    }
}

// MARK: - EViews workfiles (.wf1)
// The "New MicroTSP Workfile" layout isn't published; offsets below were worked out from real files.

enum EViewsReader {
    static let missing = 1e-37
    static let sparkPoints = 120
    static let typeNames: [Int: String] = [
        44: "Series", 35: "Scalar", 43: "Coefficient vector", 3: "Equation", 8: "Model",
        11: "String", 19: "Graph", 5: "Table",
    ]

    static func read(_ url: URL) throws -> [String: Any] {
        let d = try Data(contentsOf: url, options: .alwaysMapped)
        let magic = Data("New MicroTSP Workfile".utf8)
        guard d.count > 0x90, d.prefix(magic.count) == magic else {
            throw FormatError("This EViews workfile format can't be previewed (only the classic .wf1 layout is supported).")
        }
        func u32(_ o: Int) -> UInt32? {
            guard o >= 0, o + 4 <= d.count else { return nil }
            return d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt32.self) }
        }
        func i32(_ o: Int) -> Int { Int(Int32(bitPattern: u32(o) ?? 0)) }
        func i16(_ o: Int) -> Int {
            guard o + 2 <= d.count else { return 0 }
            return Int(Int16(bitPattern: d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt16.self) }))
        }
        func f64(_ o: Int) -> Double? {
            guard o >= 0, o + 8 <= d.count else { return nil }
            return Double(bitPattern: d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt64.self) })
        }

        let headerSize = i32(0x50)
        let objectCount = max(i32(0x72) - 1, 0)
        let freq = i16(0x7c), startSub = i16(0x7e), startYear = i32(0x80), nobs = i32(0x8c)

        func label(_ i: Int) -> String {
            guard [1, 2, 4, 12].contains(freq), startYear > 0 else { return "\(i + 1)" }
            let total = max(startSub - 1, 0) + i
            let year = startYear + total / freq, p = total % freq + 1
            switch freq {
            case 1: return "\(year)"
            case 2: return "\(year)S\(p)"
            case 4: return "\(year)Q\(p)"
            default: return String(format: "%dM%02d", year, p)
            }
        }

        var series: [[String: Any]] = []
        var scalars: [[String: Any]] = []
        var others: [[String: String]] = []
        let dir = headerSize + 22
        for i in 0 ..< min(objectCount, 20000) {
            let rec = dir + 70 * i
            guard rec + 70 <= d.count else { break }
            let nameBytes = d[(d.startIndex + rec + 26) ..< (d.startIndex + rec + 58)]
            let name = String(decoding: nameBytes.prefix { $0 != 0 }, as: UTF8.self)
            let memsize = i32(rec + 14)
            let ptr = Int(u32(rec + 18) ?? 0)
            let type = i16(rec + 66)

            switch type {
            case 44 where memsize > 0 && ptr + 22 + memsize <= d.count:
                let n = memsize / 8
                var values = [Double?](repeating: nil, count: n)
                var sum = 0.0, count = 0, lo = Double.infinity, hi = -Double.infinity
                var first = -1, last = -1
                for k in 0 ..< n {
                    guard let v = f64(ptr + 22 + 8 * k), v != missing, v.isFinite else { continue }
                    values[k] = v; sum += v; count += 1; lo = min(lo, v); hi = max(hi, v)
                    if first < 0 { first = k }
                    last = k
                }
                // Downsample for the sparkline: mean of each bucket.
                var spark: [Any] = []
                if count > 0 {
                    let span = last - first + 1, buckets = min(sparkPoints, span)
                    for b in 0 ..< buckets {
                        let a = first + b * span / buckets, z = first + (b + 1) * span / buckets
                        let vals = values[a ..< max(z, a + 1)].compactMap { $0 }
                        spark.append(vals.isEmpty ? NSNull() : vals.reduce(0, +) / Double(vals.count))
                    }
                }
                series.append([
                    "name": name, "obs": count,
                    "first": first >= 0 ? label(first) : "", "last": last >= 0 ? label(last) : "",
                    "mean": json(count > 0 ? sum / Double(count) : nil),
                    "min": json(count > 0 ? lo : nil), "max": json(count > 0 ? hi : nil),
                    "lastValue": json(last >= 0 ? values[last] : nil),
                    "spark": spark,
                ])
            case 35:
                let v = f64(ptr)
                scalars.append(["name": name, "value": json(v == missing ? nil : v)])
            default:
                others.append(["name": name, "type": typeNames[type] ?? "Other"])
            }
        }

        let freqName = [1: "Annual", 2: "Semi-annual", 4: "Quarterly", 12: "Monthly", 52: "Weekly",
                        5: "Daily (5-day)", 7: "Daily (7-day)"][freq] ?? (freq == 0 ? "Undated" : "Frequency \(freq)")
        return [
            "kind": "eviews",
            "frequency": freqName,
            "range": nobs > 0 ? "\(label(0))–\(label(nobs - 1))" : "",
            "observations": nobs,
            "objectCount": objectCount,
            "series": series, "scalars": scalars, "others": others,
        ]
    }
}
