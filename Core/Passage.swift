import Foundation

public enum StudyError: String, Error, LocalizedError, Equatable {
    case empty = "请至少输入一个英文单词。"
    case tooLong = "单篇最多 20,000 个字符，请分段保存。"
    case noChange = "标题和正文没有变化。"
    case stale = "原文或词义已更新，请重新打开。"
    case whole = "整句不能加入生词本，请缩小范围。"
    case notPhrase = "请在同一句里选取连续的英文单词。"
    case meaning = "请确认一项词义，或填写 1 到 100 字的释义。"
    case recorded = "这道题已经记录，请继续下一题。"
    case damaged = "学习记录无法读取。原文件已保留，没有覆盖。"
    case senseConflict = "这条释义与原记录不一致。原记录已保留，请改用本句义。"
    public var errorDescription: String? { rawValue }
}

public struct WordSpan: Identifiable, Sendable {
    public let id: Int
    public let range: NSRange
    public let word: String
    public let prefix: String
    public let suffix: String
}

public struct Sentence: Identifiable, Sendable {
    public let id: Int
    public let text: String
    public let words: [WordSpan]

    // All positions refer to the unmodified UTF-16 sentence. Punctuation stays in the display.
    private static let wordPattern = try! NSRegularExpression(
        pattern: #"[\p{Latin}][\p{Latin}\p{M}]*(?:['’\-‐‑][\p{Latin}][\p{Latin}\p{M}]*)*"#)
    private static let endPattern = try! NSRegularExpression(
        pattern: #"[\r\n]+|(?:[.!?。！？]+[”’"')\]】]*)(?=\s|$)|[。！？]+"#)
    private static let abbreviations: Set<String> = [
        "mr.", "mrs.", "prof.", "ms.", "dr.", "e.g.", "i.e.", "vs.", "st.", "no.", "jr.", "sr."
    ]

    public static func split(_ body: String) -> [Sentence] {
        var lines: [Sentence] = []
        let raw = body as NSString
        var start = 0
        func append(_ end: Int) {
            let line = raw.substring(with: NSRange(location: start, length: end - start))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !line.isEmpty { lines.append(Sentence(id: lines.count, text: line)) }
            start = end
        }
        for hit in endPattern.matches(in: body, range: NSRange(location: 0, length: raw.length)) {
            let end = NSMaxRange(hit.range)
            if end < raw.length, raw.substring(with: hit.range) == "." {
                let i = max(start, end - 14)
                let last = raw.substring(with: NSRange(location: i, length: end - i))
                    .split(whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
                if abbreviations.contains(last.lowercased())
                    || last.range(of: #"(?:^|[“"(])(?:[A-Z]\.)+$"#, options: .regularExpression) != nil {
                    continue
                }
            }
            append(end)
        }
        append(raw.length)
        return lines
    }

    private init(id: Int, text: String) {
        self.id = id
        self.text = text
        let raw = text as NSString
        let spans = Self.wordPattern.matches(in: text, range: NSRange(location: 0, length: raw.length))
        words = spans.enumerated().map { i, part in
            let r = part.range
            let end = i + 1 == spans.count ? raw.length : spans[i+1].range.location
            let gap = raw.substring(with: NSRange(location: NSMaxRange(r), length: end - NSMaxRange(r)))
            return WordSpan(id: i, range: r, word: raw.substring(with: r),
                            prefix: i == 0 ? raw.substring(to: r.location) : "",
                            suffix: gap.trimmingCharacters(in: .whitespaces))
        }
    }

    public func select(in version: String, from a: Int, to b: Int) throws -> SourceAnchor {
        let lo = min(a,b), hi = max(a,b)
        guard words.indices.contains(lo), words.indices.contains(hi) else { throw StudyError.notPhrase }
        if lo == 0 && hi == words.count - 1 && lo != hi { throw StudyError.whole }
        let start = words[lo].range.location
        let range = NSRange(location: start, length: NSMaxRange(words[hi].range) - start)
        guard Range(range, in: text) != nil else { throw StudyError.notPhrase }
        if lo < hi {
            let phrase = (text as NSString).substring(with: range)
            let joined = words[lo...hi].map(\.word).joined(separator: " ")
            guard Reading.normalize(phrase) == Reading.normalize(joined) else { throw StudyError.notPhrase }
        }
        return SourceAnchor(revision: version, sentence: String(id), text: text, span: range)
    }
}

public struct Revision: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let document: String
    public let number: Int
    public let title: String
    public let body: String
    public let created: Date
    public let origin: ImportKind?
    public var sentences: [Sentence] { Sentence.split(body) }

    public func resolves(_ source: SourceAnchor) -> Bool {
        guard source.revision == id else { return false }
        return resolves(source, in: sentences)
    }

    // Allow the store to parse one revision once when checking many anchors.
    func resolves(_ source: SourceAnchor, in lines: [Sentence]) -> Bool {
        guard source.revision == id, let n = Int(source.sentence) else { return false }
        guard lines.indices.contains(n) else { return false }
        let line = lines[n]
        guard source.resolve(revision: id, sentence: String(n), text: line.text) != nil,
              let a = line.words.firstIndex(where: { $0.range.location == source.start }),
              let b = line.words.firstIndex(where: { NSMaxRange($0.range) == source.start + source.count }) else { return false }
        return (try? line.select(in: id, from: a, to: b)) == source
    }
}
