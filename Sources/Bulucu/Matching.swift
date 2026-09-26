import Foundation

/// "Aynen yazdığım gibi" eşleştirme yardımcıları.
///
/// Spotlight'ın çok kelimeli içerik eşleşmesiyle aynı semantiği hedefler:
/// kelimeler **yazıldığı sırada ve bitişik** olmalı; kelimeleri ayıran
/// boşluk, satır sonu ve tire farkları esnektir; büyük/küçük harf ve
/// aksanlar yok sayılır. Kelimelerin arasında başka bir kelime varsa
/// eşleşme yoktur.
enum Matching {

    /// Sorgu birden fazla kelime içeriyor mu?
    static func isMultiWord(_ query: String) -> Bool {
        query.contains { $0.isWhitespace }
    }

    /// Baş/son boşlukları atar, iç boşlukları tek boşluğa indirir.
    static func normalized(_ query: String) -> String {
        query.split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    /// `query` ifadesinin `text` içindeki (yazıldığı sırayla, bitişik)
    /// ilk aralığını döndürür; yoksa `nil`.
    ///
    /// `NSRegularExpression` diakritik (aksan) kırpma seçeneği taşımadığı
    /// için `String.range(of:options:)` ile, kelime geçişlerinde geri
    /// aramalı olarak taranır. Bulunan aralık orijinal metin
    /// koordinatlarındadır (snippet doğrudan kullanabilir).
    static func range(in text: String, query: String) -> Range<String.Index>? {
        let words = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let first = words.first else { return nil }
        let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

        var searchStart = text.startIndex
        while let r0 = text.range(of: first, options: opts,
                                  range: searchStart..<text.endIndex) {
            if let end = matchRest(
                text, words.dropFirst(), from: r0.upperBound, opts: opts
            ) {
                return r0.lowerBound..<end
            }
            searchStart = r0.upperBound
        }
        return nil
    }

    /// Sonraki kelimeleri, bir öncekinin bittiği yerden itibaren yalnızca
    /// boşluk/satır sonu/tire ile ayrılmış olarak arar. İlk kelime
    /// geçişinde eşleşme bulunamazsa çağıran, bir sonraki geçişi dener.
    private static func matchRest(
        _ text: String,
        _ words: ArraySlice<String>,
        from cursor: String.Index,
        opts: String.CompareOptions
    ) -> String.Index? {
        guard let word = words.first else { return cursor }
        var search = cursor
        while let r = text.range(of: word, options: opts,
                                 range: search..<text.endIndex) {
            let gap = text[cursor..<r.lowerBound]
            if !gap.isEmpty,
               gap.allSatisfy({ $0.isWhitespace || $0 == "-" }),
               let end = matchRest(
                   text, words.dropFirst(), from: r.upperBound, opts: opts
               ) {
                return end
            }
            search = text.index(after: r.lowerBound)
        }
        return nil
    }

    // MARK: - Relevance (Google-like multiword search)

    /// A query word. Words of 3+ letters and the last word also match word beginnings
    /// (`behandling` → `behandlingen`).
    struct Term { let value: String; let prefix: Bool }

    struct Relevance {
        var matchedMask: UInt64 = 0
        var exactMask: UInt64 = 0
        var counts: [Int]
        /// The query words adjacent and in order (only spaces, line breaks or dashes between).
        var phrase: NSRange?
        /// Smallest UTF-16 span containing every matched word; nil below two distinct words.
        var windowSpan: Int?
        /// Best place to show: the phrase, else the tightest window, else the first word.
        var focus: NSRange?
        var ranges: [NSRange] = []
    }

    private static let compareOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    /// Distinct words of the query, in order.
    static func terms(_ query: String) -> [Term] {
        let words = sequence(query)
        var result: [Term] = []
        for (index, word) in words.enumerated() {
            let prefix = word.count >= 3 || index == words.count - 1
            if let existing = result.firstIndex(where: { $0.value.compare(word, options: compareOptions) == .orderedSame }) {
                if prefix { result[existing] = Term(value: result[existing].value, prefix: true) }
            } else { result.append(Term(value: word, prefix: prefix)) }
        }
        return result
    }

    private static func sequence(_ query: String) -> [String] {
        query.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
    }

    private static func isWordCharacter(_ unit: unichar) -> Bool {
        guard let scalar = Unicode.Scalar(unit) else { return true } // surrogate halves belong to a word
        return CharacterSet.alphanumerics.contains(scalar)
    }

    /// Occurrences of `term` that start at a word boundary; `exact` when the word ends there too.
    static func occurrences(of term: Term, in text: NSString, limit: Int = 2_000) -> [(range: NSRange, exact: Bool)] {
        var result: [(NSRange, Bool)] = []
        var search = NSRange(location: 0, length: text.length)
        while result.count < limit, search.length > 0 {
            let found = text.range(of: term.value, options: compareOptions, range: search)
            guard found.location != NSNotFound, found.length > 0 else { break }
            var end = NSMaxRange(found)
            let startsWord = found.location == 0 || !isWordCharacter(text.character(at: found.location - 1))
            let endsWord = end >= text.length || !isWordCharacter(text.character(at: end))
            if startsWord && (term.prefix || endsWord) {
                // A prefix match covers the whole word, so highlights and phrase checks see it all.
                while end < text.length, isWordCharacter(text.character(at: end)) { end += 1 }
                result.append((NSRange(location: found.location, length: end - found.location), endsWord))
            }
            search = NSRange(location: end, length: text.length - end)
        }
        return result
    }

    /// How well `text` matches a multiword query: which words occur, whether they form the
    /// phrase, and how close together they are.
    static func relevance(in text: String, query: String) -> Relevance {
        let terms = terms(query)
        let source = text as NSString
        var result = Relevance(counts: Array(repeating: 0, count: terms.count))
        var positions: [(range: NSRange, term: Int)] = []
        var starts: [[Int: NSRange]] = []
        for (index, term) in terms.enumerated() {
            let found = occurrences(of: term, in: source)
            result.counts[index] = found.count
            if !found.isEmpty { result.matchedMask |= 1 << UInt64(index) }
            if found.contains(where: \.exact) { result.exactMask |= 1 << UInt64(index) }
            positions += found.map { ($0.range, index) }
            starts.append(Dictionary(found.map { ($0.range.location, $0.range) }, uniquingKeysWith: { a, _ in a }))
        }
        positions.sort { $0.range.location < $1.range.location }
        result.ranges = positions.map(\.range)

        let words = sequence(query)
        let order = words.compactMap { word in terms.firstIndex { $0.value.compare(word, options: compareOptions) == .orderedSame } }
        if order.count > 1, order.count == words.count {
            // Phrase: each next word starts right after the previous one, separated only by spaces or dashes.
            outer: for (location, first) in starts[order[0]].sorted(by: { $0.key < $1.key }) {
                var end = NSMaxRange(first)
                for termIndex in order.dropFirst() {
                    var next: NSRange?
                    var cursor = end
                    while cursor < source.length, cursor - end < 8 {
                        let unit = source.character(at: cursor)
                        guard unit == 45 || unit == 0x2010 || unit == 0x2013 || CharacterSet.whitespacesAndNewlines.contains(Unicode.Scalar(unit) ?? " ") else { break }
                        cursor += 1
                        if let hit = starts[termIndex][cursor] { next = hit; break }
                    }
                    guard let next else { continue outer }
                    end = NSMaxRange(next)
                }
                result.phrase = NSRange(location: location, length: end - location)
                break
            }
        }

        let needed = result.matchedMask.nonzeroBitCount
        if needed >= 2 {
            var inWindow = Array(repeating: 0, count: terms.count)
            var have = 0, left = 0
            for right in positions.indices {
                let term = positions[right].term
                if inWindow[term] == 0 { have += 1 }
                inWindow[term] += 1
                while have == needed {
                    let span = NSMaxRange(positions[right].range) - positions[left].range.location
                    if span < (result.windowSpan ?? .max) {
                        result.windowSpan = span
                        result.focus = NSRange(location: positions[left].range.location, length: span)
                    }
                    let leftTerm = positions[left].term
                    inWindow[leftTerm] -= 1
                    if inWindow[leftTerm] == 0 { have -= 1 }
                    left += 1
                }
            }
        }
        result.focus = result.phrase ?? result.focus ?? positions.first?.range
        return result
    }

    /// Where a preview should scroll to: the phrase / best spot for multiword queries,
    /// the first occurrence otherwise.
    static func focus(in text: String, query: String) -> Range<String.Index>? {
        if isMultiWord(query) {
            return relevance(in: text, query: query).focus.flatMap { Range($0, in: text) }
        }
        return range(in: text, query: query)
    }
}
