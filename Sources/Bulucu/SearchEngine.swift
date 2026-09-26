import AppKit

struct SearchItem {
    let title: String
    let subtitle: String
    let kind: String
    let icon: NSImage?
    let score: Double
    let previewURL: URL?
    let action: () -> Void
    /// Set for application results — used by the right-click menu to quit the app.
    var appURL: URL? = nil
}

struct AppEntry {
    let name: String
    let url: URL
}

final class SearchEngine: NSObject {
    /// Dosya arama sonuçlarında yalnızca bunlar görünür:
    /// Word (.doc/.docx), Writer (.odt), PDF, PowerPoint (.ppt/.pptx).
    static let allowedFileExtensions: Set<String> = [
        "doc", "docx", "odt", "pdf", "ppt", "pptx",
    ]

    private(set) var apps: [AppEntry] = []
    private var filesQueries: [NSMetadataQuery] = []
    private var pendingQueries = 0
    private var fileSearchCompletion: (([SearchItem]) -> Void)?
    private var lastFileQuery = ""
    private var fileGeneration = 0
    private let fileManager = FileManager.default

    override init() {
        super.init()
        loadApplications()
    }

    // MARK: - Application scanning

    func loadApplications() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let found = Self.scanApplications()
            DispatchQueue.main.async {
                self.apps = found
            }
        }
    }

    private static func scanApplications() -> [AppEntry] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let dirs = [
            "/Applications",
            "/System/Applications",
            "/System/Applications/Utilities",
            "/Applications/Utilities",
            home + "/Applications",
        ]
        var seen = Set<String>()
        var result: [AppEntry] = []
        let fm = FileManager.default
        for dir in dirs {
            guard let enumerator = fm.enumerator(
                at: URL(fileURLWithPath: dir),
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }
            for case let url as URL in enumerator where url.pathExtension == "app" {
                enumerator.skipDescendants()
                guard seen.insert(url.path).inserted else { continue }
                let name = url.deletingPathExtension().lastPathComponent
                result.append(AppEntry(name: name, url: url))
            }
        }
        result.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return result
    }

    // MARK: - Search

    func search(
        query: String,
        onSync: @escaping ([SearchItem]) -> Void,
        onFiles: @escaping ([SearchItem]) -> Void
    ) {
        let trimmed = query.trimmingCharacters(in: .whitespaces)

        guard !trimmed.isEmpty else {
            cancelFileSearch()
            onSync(defaultItems())
            onFiles([])
            return
        }

        // ">" prefix = always treat as shell command
        if trimmed.hasPrefix(">") {
            cancelFileSearch()
            let cmd = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
            if cmd.isEmpty {
                onSync([])
            } else {
                onSync([commandItem(cmd, score: 9000)])
            }
            onFiles([])
            return
        }

        var sync: [SearchItem] = []

        // Applications
        for app in apps {
            guard let s = matchScore(app.name, query: trimmed), s >= 80 else { continue }
            sync.append(SearchItem(
                title: app.name,
                subtitle: app.url.deletingLastPathComponent().path,
                kind: "Uygulama",
                icon: NSWorkspace.shared.icon(forFile: app.url.path),
                score: s + 200,
                previewURL: app.url,
                action: { NSWorkspace.shared.open(app.url) },
                appURL: app.url
            ))
        }

        // System actions
        for action in Self.actions() {
            guard let s = matchScore(action.title, query: trimmed) else { continue }
            sync.append(SearchItem(
                title: action.title,
                subtitle: "Sistem işlemi",
                kind: "İşlem",
                icon: action.icon,
                score: s + 150,
                previewURL: nil,
                action: action.run
            ))
        }

        // Calculator
        if let value = Calculator.evaluate(trimmed) {
            let formatted = Calculator.format(value)
            sync.append(SearchItem(
                title: "\(trimmed) = \(formatted)",
                subtitle: "Sonucu panoya kopyala",
                kind: "Hesaplama",
                icon: NSImage(systemSymbolName: "equal.circle", accessibilityDescription: nil),
                score: 8000,
                previewURL: nil,
                action: {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(formatted, forType: .string)
                }
            ))
        }

        // Direct path (absolute or ~/)
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
            let expanded = (trimmed as NSString).expandingTildeInPath
            var isDir: ObjCBool = false
            if fileManager.fileExists(atPath: expanded, isDirectory: &isDir) {
                sync.append(fileItem(URL(fileURLWithPath: expanded), score: 1600, kindOverride: nil))
                if isDir.boolValue {
                    let children = (try? fileManager.contentsOfDirectory(atPath: expanded)) ?? []
                    for (i, child) in children.prefix(30).enumerated() {
                        guard !child.hasPrefix(".") else { continue }
                        sync.append(fileItem(
                            URL(fileURLWithPath: expanded).appendingPathComponent(child),
                            score: 1500 - Double(i) * 4,
                            kindOverride: nil
                        ))
                    }
                }
            }
        }

        // Web search (always available, low priority)
        if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "https://www.google.com/search?q=\(encoded)") {
            sync.append(SearchItem(
                title: "\"\(trimmed)\" için web'de ara",
                subtitle: url.absoluteString,
                kind: "Web",
                icon: NSImage(systemSymbolName: "globe", accessibilityDescription: nil),
                score: 45,
                previewURL: nil,
                action: { NSWorkspace.shared.open(url) }
            ))
        }

        // Shell fallback
        sync.append(commandItem(trimmed, score: 30))

        sync.sort { $0.score > $1.score }
        onSync(sync)

        searchFiles(trimmed) { files in
            onFiles(files)
        }
    }

    private func defaultItems() -> [SearchItem] {
        var items: [SearchItem] = []
        for (i, app) in apps.prefix(10).enumerated() {
            items.append(SearchItem(
                title: app.name,
                subtitle: app.url.deletingLastPathComponent().path,
                kind: "Uygulama",
                icon: NSWorkspace.shared.icon(forFile: app.url.path),
                score: 500 - Double(i),
                previewURL: app.url,
                action: { NSWorkspace.shared.open(app.url) },
                appURL: app.url
            ))
        }
        for action in Self.actions() {
            items.append(SearchItem(
                title: action.title,
                subtitle: "Sistem işlemi",
                kind: "İşlem",
                icon: action.icon,
                score: 100,
                previewURL: nil,
                action: action.run
            ))
        }
        return items
    }

    private func commandItem(_ cmd: String, score: Double) -> SearchItem {
        SearchItem(
            title: cmd,
            subtitle: "zsh ile çalıştır (/bin/zsh -lc)",
            kind: "Komut",
            icon: NSImage(systemSymbolName: "terminal", accessibilityDescription: nil),
            score: score,
            previewURL: nil,
            action: { CommandRunner.shared.run(cmd) }
        )
    }

    private func fileItem(
        _ url: URL,
        score: Double,
        subtitle: String? = nil,
        kindOverride: String? = nil
    ) -> SearchItem {
        var isDir: ObjCBool = false
        fileManager.fileExists(atPath: url.path, isDirectory: &isDir)
        let kind: String
        if let kindOverride {
            kind = kindOverride
        } else if isDir.boolValue {
            kind = "Klasör"
        } else if url.pathExtension.isEmpty {
            kind = "Dosya"
        } else {
            kind = url.pathExtension.uppercased()
        }
        return SearchItem(
            title: url.lastPathComponent,
            subtitle: subtitle ?? url.deletingLastPathComponent().path,
            kind: kind,
            icon: NSWorkspace.shared.icon(forFile: url.path),
            score: score,
            previewURL: url,
            action: { NSWorkspace.shared.open(url) }
        )
    }

    // MARK: - Spotlight file search

    private func cancelFileSearch() {
        fileGeneration += 1
        for q in filesQueries {
            NotificationCenter.default.removeObserver(
                self,
                name: .NSMetadataQueryDidFinishGathering,
                object: q
            )
            q.stop()
        }
        filesQueries = []
        pendingQueries = 0
        fileSearchCompletion = nil
    }

    private func searchFiles(_ query: String, completion: @escaping ([SearchItem]) -> Void) {
        cancelFileSearch()

        lastFileQuery = query
        fileSearchCompletion = completion

        // Yalnızca izinli uzantılar (Word/Writer/PDF/PPT) — Spotlight tarafında
        // da süzülür ki sonuçlar az gelsin ve içerik çıkarma işi de azalsın.
        let extClause = Self.allowedFileExtensions
            .map { "kMDItemFSName ENDSWITH[cd] '.\($0)'" }
            .joined(separator: " OR ")
        // Çok kelimede her kelime ayrı aranır: kelimeler belgede yan yana olmasa da
        // bulunur, hangi belgenin hangi kelimeleri içerdiği sıralamada kullanılır.
        let needles = Matching.isMultiWord(query) ? Matching.terms(query).map(\.value) : [query]
        for needle in needles.isEmpty ? [query] : needles {
            let q = NSMetadataQuery()
            q.searchScopes = Self.searchScopes()
            q.predicate = NSPredicate(
                format: "((kMDItemFSName CONTAINS[cd] %@) OR "
                    + "(kMDItemTextContent CONTAINS[cd] %@)) AND (\(extClause))",
                needle, needle
            )
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(metadataGathered(_:)),
                name: .NSMetadataQueryDidFinishGathering,
                object: q
            )
            filesQueries.append(q)
        }
        pendingQueries = filesQueries.count
        filesQueries.forEach { $0.start() }
    }

    @objc private func metadataGathered(_ note: Notification) {
        guard let q = note.object as? NSMetadataQuery, filesQueries.contains(where: { $0 === q }) else {
            (note.object as? NSMetadataQuery)?.stop()
            return
        }
        NotificationCenter.default.removeObserver(
            self,
            name: .NSMetadataQueryDidFinishGathering,
            object: q
        )
        q.disableUpdates()
        pendingQueries -= 1
        guard pendingQueries == 0 else { return }

        let queries = filesQueries
        let query = lastFileQuery
        let generation = fileGeneration
        let perQuery = queries.map { $0.results.compactMap { $0 as? NSMetadataItem } }
        DebugLog.p("metadataGathered: \(perQuery.map(\.count)) sonuç — buildMatches arka plana")

        // Freeze fix: scanning indexed *content* of dense files (snippets, string
        // searches over multi-MB texts) must never happen on the main thread.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let matches = perQuery.count > 1
                ? Self.buildRelevanceMatches(perTerm: perQuery, query: query)
                : Self.buildMatches(from: perQuery.first ?? [], query: query)
            DebugLog.p("buildMatches bitti: \(matches.count) eşleşme — main'e item map")
            DispatchQueue.main.async {
                guard let self else { return }
                queries.forEach { $0.stop() }
                guard generation == self.fileGeneration else { return }
                self.filesQueries = []
                let completion = self.fileSearchCompletion
                self.fileSearchCompletion = nil
                let t0 = Date()
                let items = matches.map {
                    self.fileItem($0.url, score: $0.score,
                                  subtitle: $0.subtitle, kindOverride: $0.kind)
                }
                DebugLog.p(String(
                    format: "fileItem map (%d öğe, ikonlar) ANA THREAD'de %.0f ms",
                    items.count, Date().timeIntervalSince(t0) * 1000))
                completion?(items)
            }
        }
    }

    private struct FileMatch {
        let url: URL
        let score: Double
        let subtitle: String?
        let kind: String?
    }

    private static func buildMatches(
        from results: [NSMetadataItem],
        query: String
    ) -> [FileMatch] {
        var seen = Set<String>()
        var matches: [FileMatch] = []
        var nameRank = 0
        var contentRank = 0
        let contentCap = 12 // content matches extracted per query (bounds worst case)
        let maxContentFileSize = 8_000_000 // skip very large files

        for item in results {
            guard matches.count < 60 else { break }
            guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { continue }
            guard !path.contains("/.Trash/") else { continue }
            let url = URL(fileURLWithPath: path)
            guard Self.allowedFileExtensions.contains(url.pathExtension.lowercased())
            else { continue }
            guard seen.insert(path).inserted else { continue }
            let name = url.lastPathComponent
            guard !name.hasPrefix(".") else { continue }

            if let r = Matching.range(in: name, query: query) {
                // File name match — rank by prefix quality
                let prefixBonus = r.lowerBound == name.startIndex ? 120.0 : 0.0
                let score = 400 + prefixBonus - Double(nameRank) * 4
                nameRank += 1
                matches.append(FileMatch(url: url, score: score, subtitle: nil, kind: nil))
            } else {
                // Spotlight matched the CONTENT (kMDItemTextContent is query-only and
                // cannot be read back), so we extract the text ourselves for the
                // snippet. Runs on this background queue; results are cached for
                // the preview pane.
                guard contentRank < contentCap else { continue }
                let size = (item.value(forAttribute: "kMDItemFSSize") as? NSNumber)?.int64Value ?? 0
                if size > maxContentFileSize { continue }
                contentRank += 1

                let score = 260 - Double(contentRank) * 3
                let ext = url.pathExtension
                let kindLabel = ext.isEmpty ? "İçerik" : "\(ext.uppercased()) içerik"

                if let extracted = TextExtractor.extractSync(url), !extracted.isEmpty {
                    // "Aynen yazdığım gibi": yazılan ifadeyi çıkarılan metinde
                    // bulup BAĞLAMI onun çevresinden al. Bulunamazsa (çıkarıcı
                    // metni Spotlight'ınkiyle aynı yazmamış olabilir) dosya
                    // yine gösterilir ama İÇERİĞİ OLMAYAN sahte bağlam
                    // (metnin ilk 100 harfi) asla gösterilmez.
                    if let r = Matching.range(in: extracted, query: query) {
                        DebugLog.p("content.snippet: ifade bulundu — \(url.lastPathComponent)")
                        matches.append(FileMatch(
                            url: url, score: score,
                            subtitle: TextExtractor.snippet(in: extracted, around: r),
                            kind: kindLabel))
                    } else {
                        DebugLog.p("content.snippet: çıkarıcıda ifade yok — "
                            + "snippetsiz göster: \(url.lastPathComponent)")
                        matches.append(FileMatch(
                            url: url, score: score, subtitle: nil, kind: kindLabel))
                    }
                } else {
                    // Spotlight says it matches but we can't read it — still show it.
                    matches.append(FileMatch(
                        url: url, score: score, subtitle: nil, kind: kindLabel))
                }
            }
        }
        return matches
    }

    /// Google-like ranking for multiword queries. `perTerm[i]` holds Spotlight's results for
    /// the i-th word (name or content). Files with every word come first, then files with the
    /// rarest words; among the top files the extracted text rewards the adjacent phrase and
    /// words close together.
    private static func buildRelevanceMatches(
        perTerm: [[NSMetadataItem]],
        query: String
    ) -> [FileMatch] {
        let terms = Matching.terms(query)
        guard terms.count == perTerm.count else { return [] }
        struct Candidate {
            let url: URL
            var mask: UInt64 = 0
            var nameMask: UInt64 = 0
            var size: Int64 = 0
            let order: Int
        }
        var candidates: [String: Candidate] = [:]
        var frequency = Array(repeating: 0, count: terms.count)
        for (index, items) in perTerm.enumerated() {
            for item in items {
                guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                      !path.contains("/.Trash/") else { continue }
                let url = URL(fileURLWithPath: path)
                guard allowedFileExtensions.contains(url.pathExtension.lowercased()),
                      !url.lastPathComponent.hasPrefix(".") else { continue }
                var candidate = candidates[path] ?? Candidate(url: url, order: candidates.count)
                if candidate.mask & (1 << UInt64(index)) == 0 { frequency[index] += 1 }
                candidate.mask |= 1 << UInt64(index)
                if !Matching.occurrences(of: terms[index], in: url.lastPathComponent as NSString, limit: 1).isEmpty {
                    candidate.nameMask |= 1 << UInt64(index)
                }
                candidate.size = (item.value(forAttribute: "kMDItemFSSize") as? NSNumber)?.int64Value ?? 0
                candidates[path] = candidate
            }
        }
        guard !candidates.isEmpty else { return [] }

        let total = Double(candidates.count)
        let weights = frequency.map { df in df == 0 ? 0 : log(1 + (total - Double(df) + 0.5) / (Double(df) + 0.5)) }
        let totalWeight = max(weights.reduce(0, +), .leastNormalMagnitude)
        func coverage(_ mask: UInt64) -> Double {
            terms.indices.reduce(0) { mask & (1 << UInt64($1)) != 0 ? $0 + weights[$1] : $0 } / totalWeight
        }
        let fullMask: UInt64 = (1 << UInt64(terms.count)) - 1
        var ranked = candidates.values.sorted {
            if ($0.mask == fullMask) != ($1.mask == fullMask) { return $0.mask == fullMask }
            let a = coverage($0.mask), b = coverage($1.mask)
            if a != b { return a > b }
            let an = coverage($0.nameMask), bn = coverage($1.nameMask)
            return an != bn ? an > bn : $0.order < $1.order
        }
        ranked = Array(ranked.prefix(60))

        struct Scored { let match: FileMatch; let complete: Bool; let score: Double }
        var scored: [Scored] = []
        let contentCap = 15 // files whose text is extracted per query (bounds worst case)
        let maxContentFileSize: Int64 = 8_000_000
        for (rank, candidate) in ranked.enumerated() {
            let missing = terms.indices.filter { candidate.mask & (1 << UInt64($0)) == 0 }.map { terms[$0].value }
            let ext = candidate.url.pathExtension
            var kind = candidate.nameMask == candidate.mask ? ext.uppercased() : "\(ext.uppercased()) içerik"
            if !missing.isEmpty { kind += " · Eksik: " + missing.joined(separator: ", ") }
            var score = 100 * coverage(candidate.mask) + 20 * coverage(candidate.nameMask)
            var subtitle: String?
            if rank < contentCap, candidate.size <= maxContentFileSize,
               let text = TextExtractor.extractSync(candidate.url), !text.isEmpty {
                let relevance = Matching.relevance(in: text, query: query)
                let proximity = relevance.windowSpan.map { span in
                    1 / (1 + Double(max(0, span - terms.reduce(0) { $0 + $1.value.utf16.count })) / 60)
                } ?? 0
                let frequency = terms.indices.reduce(0.0) { $0 + weights[$1] * log(1 + Double(relevance.counts[$1])) } / totalWeight
                score += (relevance.phrase == nil ? 0 : 40) + 25 * proximity
                    + 10 * coverage(relevance.exactMask) + 5 * min(frequency, 3)
                if let focus = relevance.focus, let range = Range(focus, in: text) {
                    subtitle = TextExtractor.snippet(in: text, around: range)
                }
            }
            scored.append(Scored(match: FileMatch(url: candidate.url, score: 0, subtitle: subtitle, kind: kind),
                                 complete: candidate.mask == fullMask, score: score))
        }
        scored.sort { $0.complete != $1.complete ? $0.complete : $0.score > $1.score }
        // Listed after apps that match the query, above web search and shell fallbacks.
        return scored.enumerated().map { index, item in
            FileMatch(url: item.match.url, score: 450 - Double(index) * 3,
                      subtitle: item.match.subtitle, kind: item.match.kind)
        }
    }

    private static func searchScopes() -> [Any] {
        // Only the Desktop and its subfolders, per user request.
        let desktop = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop")
        if FileManager.default.fileExists(atPath: desktop.path) {
            return [desktop]
        }
        return [FileManager.default.homeDirectoryForCurrentUser]
    }

    // MARK: - System actions

    private static func actions() -> [(title: String, icon: NSImage?, run: () -> Void)] {
        [
            (
                "Ekranı Kilitle",
                NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil),
                { lockScreen() }
            ),
            (
                "Uyku Moduna Geç",
                NSImage(systemSymbolName: "moon.fill", accessibilityDescription: nil),
                { runOsascript("tell application \"System Events\" to sleep") }
            ),
            (
                "Çöp Kutusunu Boşalt",
                NSImage(systemSymbolName: "trash", accessibilityDescription: nil),
                { runOsascript("tell application \"Finder\" to empty trash") }
            ),
            (
                "Bulucu'yu Kapat",
                NSImage(systemSymbolName: "power", accessibilityDescription: nil),
                { NSApp.terminate(nil) }
            ),
        ]
    }

    // MARK: - Scoring

    /// Returns a score for `query` inside `text`, or nil when it does not match.
    func matchScore(_ text: String, query: String) -> Double? {
        guard !query.isEmpty else { return nil }

        // Çok kelimeli sorgular: YAZILDIĞI GİBİ eşleşir (kelimeler sırayla ve
        // bitişik; boşluk/tire esnek, büyük-küçük/aksan önemsiz). Fuzzy
        // eşleşme yok — yazılanın dışında sonuç gelmesin.
        if Matching.isMultiWord(query) {
            guard let r = Matching.range(in: text, query: query) else { return nil }
            let idx = text.distance(from: text.startIndex, to: r.lowerBound)
            let prefixBonus = idx == 0 ? 300.0 : (idx <= 3 ? 120.0 : 0.0)
            return 400 - Double(idx) * 4 + prefixBonus
        }

        let t = text.lowercased()
        let q = query.lowercased()
        if t == q { return 1000 }
        if let range = t.range(of: q) {
            let idx = t.distance(from: t.startIndex, to: range.lowerBound)
            let prefixBonus = idx == 0 ? 300.0 : (idx <= 3 ? 120.0 : 0.0)
            return 400 - Double(idx) * 4 + prefixBonus
        }

        // Fuzzy subsequence match
        var pos = t.startIndex
        var lastMatch: String.Index?
        var score = 150.0
        for ch in q {
            guard let idx = t[pos...].firstIndex(of: ch) else { return nil }
            if let lm = lastMatch {
                let gap = t.distance(from: t.index(after: lm), to: idx)
                if gap == 0 {
                    score += 25
                } else {
                    score -= 10 + Double(gap) * 1.5
                }
            }
            lastMatch = idx
            pos = t.index(after: idx)
        }
        return max(score, 81)
    }
}

// MARK: - Calculator

enum Calculator {
    static func evaluate(_ input: String) -> Double? {
        let s = input.replacingOccurrences(of: ",", with: "")
        guard s.contains(where: { "+-*/^()".contains($0) }) else { return nil }
        guard s.contains(where: { $0.isNumber }) else { return nil }
        guard s.allSatisfy({ $0.isNumber || "+-*/^(). ".contains($0) }) else { return nil }
        var parser = ExprParser(Array(s))
        guard let value = parser.expr(), parser.atEnd else { return nil }
        guard value.isFinite else { return nil }
        return value
    }

    static func format(_ value: Double) -> String {
        if value == value.rounded() && abs(value) < 1e15 {
            return String(Int64(value))
        }
        var s = String(format: "%.6f", value)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }

    private struct ExprParser {
        let chars: [Character]
        var i = 0

        init(_ chars: [Character]) { self.chars = chars }

        mutating func skip() {
            while i < chars.count && chars[i] == " " { i += 1 }
        }

        func peek() -> Character? {
            i < chars.count ? chars[i] : nil
        }

        var atEnd: Bool {
            var j = i
            while j < chars.count && chars[j] == " " { j += 1 }
            return j >= chars.count
        }

        mutating func expr() -> Double? {
            guard var v = term() else { return nil }
            while true {
                skip()
                guard let c = peek(), c == "+" || c == "-" else { break }
                i += 1
                guard let r = term() else { return nil }
                v = c == "+" ? v + r : v - r
            }
            return v
        }

        mutating func term() -> Double? {
            guard var v = power() else { return nil }
            while true {
                skip()
                guard let c = peek(), c == "*" || c == "/" || c == "%" else { break }
                i += 1
                guard let r = power() else { return nil }
                switch c {
                case "*": v *= r
                case "/": v /= r
                default: v = v.truncatingRemainder(dividingBy: r)
                }
            }
            return v
        }

        mutating func power() -> Double? {
            guard var base = unary() else { return nil }
            skip()
            if peek() == "^" {
                i += 1
                guard let e = power() else { return nil }
                base = pow(base, e)
            }
            return base
        }

        mutating func unary() -> Double? {
            skip()
            if peek() == "-" {
                i += 1
                guard let v = unary() else { return nil }
                return -v
            }
            if peek() == "+" {
                i += 1
                return unary()
            }
            return primary()
        }

        mutating func primary() -> Double? {
            skip()
            if peek() == "(" {
                i += 1
                guard let v = expr() else { return nil }
                skip()
                guard peek() == ")" else { return nil }
                i += 1
                return v
            }
            guard let c = peek(), c.isNumber || c == "." else { return nil }
            var str = ""
            while let ch = peek(), ch.isNumber || ch == "." {
                str.append(ch)
                i += 1
            }
            return Double(str)
        }
    }
}

func runOsascript(_ source: String) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    task.arguments = ["-e", source]
    try? task.run()
}

/// Locks the screen without requiring any TCC permission.
/// Uses the (private but stable) SACLockScreenImmediate from Login.framework,
/// falling back to the Ctrl+Cmd+Q system shortcut.
func lockScreen() {
    if let handle = dlopen(
        "/System/Library/Frameworks/Login.framework/Versions/A/Login",
        RTLD_LAZY
    ), let symbol = dlsym(handle, "SACLockScreenImmediate") {
        typealias LockFn = @convention(c) () -> Void
        unsafeBitCast(symbol, to: LockFn.self)()
        return
    }
    runOsascript("tell application \"System Events\" to keystroke \"q\" using {command down, control down}")
}
