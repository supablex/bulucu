import AppKit
import PDFKit

/// Extracts plain text from documents so results can be previewed and copied:
/// PDF (PDFKit), Word/RichText/HTML (textutil), OOXML & OpenDocument (unzip + XML),
/// plain text/code (direct read), everything else falls back to LibreOffice (if installed).
enum TextExtractor {
    static let textPreferred: Set<String> = [
        // plain text & code
        "txt", "md", "markdown", "csv", "tsv", "json", "xml", "yml", "yaml",
        "plist", "log", "ini", "conf", "cfg", "toml", "css", "js", "jsx",
        "ts", "tsx", "swift", "py", "rb", "php", "java", "c", "h", "cpp",
        "hpp", "m", "mm", "sh", "bash", "zsh", "fish", "pl", "lua", "r",
        "sql", "tex", "bat", "ps1", "vue", "go", "rs", "kt", "kts", "gradle",
        "env", "strings", "diff", "patch", "gitignore",
        // documents
        "pdf", "doc", "docx", "ppt", "pptx", "xls", "xlsx",
        "odt", "ods", "odp", "rtf", "rtfd", "html", "htm", "webarchive", "wordml",
    ]

    private static let plainTextExtensions: Set<String> = [
        "txt", "md", "markdown", "csv", "tsv", "json", "xml", "yml", "yaml",
        "plist", "log", "ini", "conf", "cfg", "toml", "css", "js", "jsx",
        "ts", "tsx", "swift", "py", "rb", "php", "java", "c", "h", "cpp",
        "hpp", "m", "mm", "sh", "bash", "zsh", "fish", "pl", "lua", "r",
        "sql", "tex", "bat", "ps1", "vue", "go", "rs", "kt", "kts", "gradle",
        "env", "strings", "diff", "patch", "gitignore",
    ]

    private static let textutilExtensions: Set<String> = [
        "doc", "docx", "rtf", "rtfd", "html", "htm", "webarchive", "wordml", "txt",
    ]

    private static let zipMembers: [String: [String]] = [
        "docx": ["word/document.xml"],
        "pptx": ["ppt/slides/*.xml"],
        "xlsx": ["xl/sharedStrings.xml"],
        "odt": ["content.xml"],
        "ods": ["content.xml"],
        "odp": ["content.xml"],
    ]

    static func isTextPreferred(_ url: URL) -> Bool {
        textPreferred.contains(url.pathExtension.lowercased())
    }

    // MARK: - Async entry point

    private static let queue = DispatchQueue(label: "gobar.text-extractor", qos: .userInitiated)
    private static let cacheLock = NSLock()
    private static var cache: [String: (text: String?, date: Date?)] = [:]

    static func extract(_ url: URL, completion: @escaping (String?) -> Void) {
        queue.async {
            let text = extractSync(url)
            DispatchQueue.main.async { completion(text) }
        }
    }

    static func extractSync(_ url: URL) -> String? {
        let ext = url.pathExtension.lowercased()

        // Cache hit (same path, unchanged file)
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate
        cacheLock.lock()
        let hit = cache[url.path]
        cacheLock.unlock()
        if let hit, hit.date == mtime, hit.date != nil {
            return hit.text
        }

        let text = extractInternal(url, ext: ext)

        cacheLock.lock()
        if cache.count > 60 { cache.removeAll() }
        cache[url.path] = (text, mtime)
        cacheLock.unlock()
        return text
    }

    private static func extractInternal(_ url: URL, ext: String) -> String? {
        if ext == "pdf" {
            guard let str = PDFDocument(url: url)?.string else { return nil }
            return clean(str)
        }

        // OOXML / OpenDocument / flat XML inside zip archives
        if let members = zipMembers[ext], let s = unzipText(url, members: members), !s.isEmpty {
            return s
        }

        // Apple textutil (doc, rtf, html, old-style word files…)
        if textutilExtensions.contains(ext), let s = runTextutil(url), !s.isEmpty {
            return clean(s)
        }

        // Plain text / source code
        if plainTextExtensions.contains(ext), let s = readPlainText(url), !s.isEmpty {
            return s
        }

        // LibreOffice fallback: old .ppt/.xls/.doc or anything else we understand
        if textPreferred.contains(ext), let s = convertWithLibreOffice(url), !s.isEmpty {
            return s
        }

        return nil
    }

    // MARK: - Readers

    private static func readPlainText(_ url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        let data = readCapped(handle, limit: 4 * 1024 * 1024)
        try? handle.close()
        guard !data.isEmpty else { return nil }
        if let str = String(data: data, encoding: .utf8) { return clean(str) }
        // The cap may have split a multi-byte character — retry without the tail.
        if data.count > 3, let str = String(data: data.dropLast(3), encoding: .utf8) {
            return clean(str)
        }
        guard let str = String(data: data, encoding: .isoLatin1) else { return nil }
        return clean(str)
    }

    /// Reads at most `limit` bytes so a multi-GB file can never freeze the app.
    private static func readCapped(_ handle: FileHandle, limit: Int) -> Data {
        var data = Data()
        while data.count < limit {
            let chunk = handle.readData(ofLength: min(64 * 1024, limit - data.count))
            if chunk.isEmpty { break }
            data.append(chunk)
        }
        return data
    }

    private static func runTextutil(_ url: URL) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
        p.arguments = ["-convert", "txt", "-enc", "UTF-8", "-stdout", url.path]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let limit = 4 * 1024 * 1024
        let data = readCapped(pipe.fileHandleForReading, limit: limit)
        if data.count >= limit { p.terminate() }
        p.waitUntilExit()
        guard p.terminationStatus == 0 || !data.isEmpty else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func unzipText(_ url: URL, members: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = ["-p", url.path] + members
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let limit = 4 * 1024 * 1024
        let data = readCapped(pipe.fileHandleForReading, limit: limit)
        if data.count >= limit { p.terminate() }
        p.waitUntilExit()
        guard !data.isEmpty, let raw = String(data: data, encoding: .utf8) else { return nil }
        let stripped = stripXML(raw)
        return stripped.isEmpty ? nil : stripped
    }

    private static func convertWithLibreOffice(_ url: URL) -> String? {
        guard let soffice = libreOfficePath() else { return nil }
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("gobar-lo-\(UUID().uuidString)")
        try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: soffice)
        p.arguments = [
            "--headless", "--norestore", "--invisible",
            "-env:UserInstallation=file://\(tmp.path)-profile",
            "--convert-to", "pdf", "--outdir", tmp.path, url.path,
        ]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }

        // Safety: never hang the extractor for more than 20s
        let proc = p
        DispatchQueue.global().asyncAfter(deadline: .now() + 20) {
            if proc.isRunning { proc.terminate() }
        }
        p.waitUntilExit()

        let files = (try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)) ?? []
        guard let pdfURL = files.first(where: { $0.pathExtension.lowercased() == "pdf" }) else {
            return nil
        }
        guard let str = PDFDocument(url: pdfURL)?.string else { return nil }
        return clean(str)
    }

    private static func libreOfficePath() -> String? {
        let candidates = [
            "/Applications/LibreOffice.app/Contents/MacOS/soffice",
            "/Applications/OpenOffice.app/Contents/MacOS/soffice",
            "/Applications/NeoOffice.app/Contents/MacOS/NeoOffice",
            "/usr/local/bin/soffice",
            "/opt/homebrew/bin/soffice",
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }

    // MARK: - XML → text

    private static func stripXML(_ raw: String) -> String {
        var s = raw
        let lineBreaks = [
            "<w:br[^>]*/>", "<w:cr[^>]*/>", "<a:br[^>]*/>",
            "<text:line-break/>", "<text:tab/>", "<tab/>",
            "</w:p>", "</a:p>", "</text:p>", "</w:tr>", "</a:tr>",
        ]
        for pattern in lineBreaks {
            s = s.replacingOccurrences(of: pattern, with: "\n", options: .regularExpression)
        }
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return clean(decodeEntities(s))
    }

    private static func decodeEntities(_ s: String) -> String {
        guard let re = try? NSRegularExpression(
            pattern: "&(#x?[0-9a-fA-F]+|amp|lt|gt|quot|apos);"
        ) else { return s }
        let ns = s as NSString
        let range = NSRange(location: 0, length: ns.length)
        var result = ""
        var last = 0
        for m in re.matches(in: s, range: range) {
            result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let token = ns.substring(with: m.range)
            result += decodeEntity(token) ?? token
            last = m.range.location + m.range.length
        }
        result += ns.substring(from: last)
        return result
    }

    private static func decodeEntity(_ token: String) -> String? {
        switch token {
        case "&amp;": return "&"
        case "&lt;": return "<"
        case "&gt;": return ">"
        case "&quot;": return "\""
        case "&apos;": return "'"
        default: break
        }
        var body = Substring(token.dropFirst().dropLast()) // "#…"
        guard body.first == "#" else { return nil }
        body = body.dropFirst()
        var hex = false
        if body.first == "x" || body.first == "X" {
            hex = true
            body = body.dropFirst()
        }
        guard let v = UInt32(body, radix: hex ? 16 : 10),
              let scalar = Unicode.Scalar(v) else { return nil }
        return String(Character(scalar))
    }

    private static func clean(_ s: String) -> String {
        var out = s
        // Truncate BEFORE any regex work — never normalize multi-MB strings.
        if out.count > 400_000 { out = String(out.prefix(400_000)) }
        out = out
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        out = out.replacingOccurrences(
            of: "[ \\t\\n]{3,}",
            with: "\n\n",
            options: .regularExpression
        )
        out = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if out.count > 300_000 {
            out = String(out.prefix(300_000)) + "\n\n… (metin kırpıldı)"
        }
        return out
    }

    // MARK: - Snippets for content matches

    /// Window of `text` around `range` (the match found by `Matching.range`).
    static func snippet(in text: String, around r: Range<String.Index>) -> String {
        let radius = 70
        let start = text.index(r.lowerBound, offsetBy: -radius, limitedBy: text.startIndex)
            ?? text.startIndex
        let end = text.index(r.upperBound, offsetBy: radius, limitedBy: text.endIndex)
            ?? text.endIndex

        var s = String(text[start..<end])
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if start > text.startIndex { s = "…" + s }
        if end < text.endIndex { s = s + "…" }
        return s
    }
}
