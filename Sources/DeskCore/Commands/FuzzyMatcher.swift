import Foundation

/// Case- and diacritic-insensitive subsequence matching with scoring, for the command palette.
///
/// Every query character must appear in the text in order. The best alignment is found
/// by dynamic programming and scored with bonuses for matching at the start, at word
/// boundaries (spaces, punctuation, camelCase, letter/digit changes) and for runs of
/// consecutive characters, minus a penalty for gaps. Ranking is fully deterministic.
public struct FuzzyMatcher: Sendable {
    public struct Weights: Sendable {
        public var match = 1.0
        public var startOfText = 8.0
        public var wordBoundary = 6.0
        public var consecutive = 4.0
        /// Charged once per gap between matched characters…
        public var gapStart = 1.5
        /// …plus this per skipped character.
        public var gapPerCharacter = 0.15
        /// Per character before the first match, capped by `maxLeadingPenalty`.
        public var leadingPerCharacter = 0.3
        public var maxLeadingPenalty = 3.0
        /// Added when the whole query is a prefix of the text, and again when equal to it.
        public var prefixBonus = 10.0
        public var exactBonus = 10.0
        /// Keyword matches count for this fraction of a title match.
        public var keywordFactor = 0.75
        /// Recency boost for the most recent command, decreasing linearly down the list.
        public var recencyBonus = 3.0
        public init() {}
    }

    public var weights: Weights

    public init(weights: Weights = Weights()) {
        self.weights = weights
    }

    // MARK: - Scoring

    /// The score of `query` against `text`, or nil when `query` is not a subsequence of it.
    /// An empty query matches everything with score 0.
    public func score(_ query: String, in text: String) -> Double? {
        score(Normalized(query), in: Normalized(text))
    }

    /// Best of the title score and the (discounted) keyword scores.
    public func score(_ query: String, item: CommandItem) -> Double? {
        score(Normalized(query), item: item)
    }

    private func score(_ query: Normalized, item: CommandItem) -> Double? {
        var best = score(query, in: Normalized(item.title))
        for keyword in item.keywords {
            guard let value = score(query, in: Normalized(keyword)) else { continue }
            let discounted = value * weights.keywordFactor
            if best.map({ discounted > $0 }) ?? true { best = discounted }
        }
        return best
    }

    private func score(_ query: Normalized, in text: Normalized) -> Double? {
        let q = query.lower, t = text.lower
        if q.isEmpty { return 0 }
        if q.count > t.count { return nil }
        let w = weights
        let n = t.count
        let impossible = -Double.infinity

        // bonus[j]: what matching a character at text position j is worth on its own.
        var bonus = [Double](repeating: w.match, count: n)
        for j in 0..<n {
            if j == 0 { bonus[j] += w.startOfText } else if text.isBoundary(at: j) { bonus[j] += w.wordBoundary }
        }

        // previous[j]: best score with query[i-1] matched exactly at text position j.
        var previous = [Double](repeating: impossible, count: n)
        for j in 0..<n where t[j] == q[0] {
            previous[j] = bonus[j] - min(Double(j) * w.leadingPerCharacter, w.maxLeadingPenalty)
        }
        for i in 1..<q.count {
            var current = [Double](repeating: impossible, count: n)
            // Running max over k ≤ j-2 of previous[k] + gapPerCharacter * k, so that a
            // gap from k to j costs gapStart + gapPerCharacter * (j - k - 1).
            var bestBeforeGap = impossible
            for j in i..<n {
                if j >= 2, previous[j - 2] > impossible {
                    bestBeforeGap = max(bestBeforeGap, previous[j - 2] + w.gapPerCharacter * Double(j - 2))
                }
                guard t[j] == q[i] else { continue }
                var value = impossible
                if previous[j - 1] > impossible { value = previous[j - 1] + w.consecutive }
                if bestBeforeGap > impossible {
                    value = max(value, bestBeforeGap - w.gapPerCharacter * Double(j - 1) - w.gapStart)
                }
                if value > impossible { current[j] = value + bonus[j] }
            }
            previous = current
        }
        guard var result = previous.max(), result > impossible else { return nil }
        if t.starts(with: q) {
            result += w.prefixBonus
            if t.count == q.count { result += w.exactBonus }
        }
        return result
    }

    // MARK: - Ranking

    /// Items matching `query`, best first. Ties are broken by category order, then title,
    /// then id, so the result never depends on input order.
    ///
    /// With an empty query: recently performed commands first (most recent first), then
    /// desk's own commands by category in their given order, then applications by title.
    public func rank(_ items: [CommandItem], query: String, recents: [String] = []) -> [CommandItem] {
        let normalizedQuery = Normalized(query.trimmingCharacters(in: .whitespacesAndNewlines))
        let recentRank = Dictionary(recents.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })

        if normalizedQuery.lower.isEmpty {
            let indexed = Array(items.enumerated())
            return indexed.sorted { a, b in
                let ra = recentRank[a.element.id], rb = recentRank[b.element.id]
                switch (ra, rb) {
                case let (x?, y?): return x < y
                case (.some, nil): return true
                case (nil, .some): return false
                case (nil, nil): break
                }
                let ca = a.element.category.defaultRank, cb = b.element.category.defaultRank
                if ca != cb { return ca < cb }
                if a.element.category == .application {
                    return Self.titleOrder(a.element, b.element)
                }
                return a.offset < b.offset
            }.map(\.element)
        }

        var scored: [(item: CommandItem, score: Double)] = []
        scored.reserveCapacity(items.count)
        for item in items {
            guard var value = score(normalizedQuery, item: item) else { continue }
            if let rank = recentRank[item.id], !recents.isEmpty {
                value += weights.recencyBonus * Double(recents.count - rank) / Double(recents.count)
            }
            scored.append((item, value))
        }
        return scored.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            let ca = a.item.category.defaultRank, cb = b.item.category.defaultRank
            if ca != cb { return ca < cb }
            return Self.titleOrder(a.item, b.item)
        }.map(\.item)
    }

    private static func titleOrder(_ a: CommandItem, _ b: CommandItem) -> Bool {
        let ta = Normalized(a.title).lowerString, tb = Normalized(b.title).lowerString
        if ta != tb { return ta < tb }
        return a.id < b.id
    }
}

/// Text folded for matching: diacritics removed, compared in lower case, with the
/// original case kept to detect camelCase boundaries.
private struct Normalized {
    let folded: [Character]
    let lower: [Character]

    init(_ text: String) {
        let stripped = text.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        var folded: [Character] = []
        var lower: [Character] = []
        folded.reserveCapacity(stripped.count)
        lower.reserveCapacity(stripped.count)
        for character in stripped {
            // Keep one character per character so positions line up (ß → "ss" would not).
            let lowered = character.lowercased()
            folded.append(character)
            lower.append(lowered.count == 1 ? Character(lowered) : character)
        }
        self.folded = folded
        self.lower = lower
    }

    var lowerString: String { String(lower) }

    /// Whether position `j` (> 0) starts a word.
    func isBoundary(at j: Int) -> Bool {
        let before = folded[j - 1], here = folded[j]
        if !(before.isLetter || before.isNumber) { return here.isLetter || here.isNumber }
        if before.isLowercase && here.isUppercase { return true }
        if before.isLetter && here.isNumber { return true }
        if before.isNumber && here.isLetter { return true }
        return false
    }
}
