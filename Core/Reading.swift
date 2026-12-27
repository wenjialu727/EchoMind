import Foundation

/// A display gloss may be edited without changing the identity of a sense.
public struct Sense: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public let term: String
    public let part: String
    public let meaning: String
    public let clue: String
}

public struct Example: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public let text: String
    public let sense: String
    public let surface: String
    public let occurrence: Int
}

public enum ReadingError: Error, Equatable {
    case invalidContent, duplicateID, invalidReference, selectionNotFound
}

/// UIKit uses UTF-16 offsets. Resolve only inside the exact source version and sentence.
public struct SourceAnchor: Codable, Hashable, Sendable {
    public let revision: String
    public let sentence: String
    public let snapshot: String
    public let start: Int
    public let count: Int

    init(revision: String, sentence: String, text: String, span: NSRange) {
        self.revision = revision
        self.sentence = sentence
        snapshot = text
        start = span.location
        count = span.length
    }

    public var selected: String {
        guard let span = resolve(revision: revision, sentence: sentence, text: snapshot) else { return "" }
        return String(snapshot[span])
    }

    public init(revision: String, sentence: String, text: String, surface: String, occurrence: Int) throws {
        guard occurrence >= 0, !surface.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw ReadingError.selectionNotFound }
        let needle = NSRegularExpression.escapedPattern(for: surface)
        let pattern = #"(?<![\p{L}\p{M}\p{N}_])"# + needle + #"(?![\p{L}\p{M}\p{N}_])"#
        let expression = try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        let matches = expression.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard matches.indices.contains(occurrence) else { throw ReadingError.selectionNotFound }
        let range = matches[occurrence].range
        guard Range(range, in: text) != nil else { throw ReadingError.selectionNotFound }
        self.revision = revision
        self.sentence = sentence
        snapshot = text
        start = range.location
        count = range.length
    }

    public func resolve(revision: String, sentence: String, text: String) -> Range<String.Index>? {
        guard revision == self.revision, sentence == self.sentence,
              text.utf8.elementsEqual(snapshot.utf8), start >= 0, count > 0,
              start <= text.utf16.count, count <= text.utf16.count - start
        else { return nil }
        return Range(NSRange(location: start, length: count), in: text)
    }
}

public struct Reading: Sendable {
    private struct Input: Decodable {
        let title: String
        let version: String
        let entries: [Sense]
        let examples: [Example]
    }

    public struct Line: Identifiable, Sendable {
        public let id: String
        public let anchor: SourceAnchor
        public let sense: Sense
        public let prefix: String
        public let marked: String
        public let suffix: String
    }

    public let title: String
    public let lines: [Line]
    public let terms: [String]
    private let index: [String: [Sense]]
    public let lexicon: Lexicon?
    public private(set) var catalog = ExamCatalog()

    public static func normalize(_ term: String) -> String {
        term.precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "’", with: "'")
            .lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public func lookup(_ term: String) -> [Sense] {
        let key = Self.normalize(term)
        if let original = index[key] { return original }
        guard let lexicon else { return [] }
        var result = [Sense]()
        for entry in lexicon.entries(key) {
            if let originals = index[entry.word] {
                result += originals.map { Sense(id:"form.\(key).\($0.id)",term:key,part:$0.part,
                                                meaning:$0.meaning,clue:$0.clue) }
            } else {
                result += entry.senses(for:key)
            }
        }
        var seen = Set<String>()
        return result.filter { seen.insert($0.meaning).inserted }
    }

    public init(data: Data, supplement: Data? = nil, lexicon: Lexicon? = nil, exam: Data? = nil) throws {
        self.lexicon = lexicon
        let input = try JSONDecoder().decode(Input.self, from: data)
        let extra = try supplement.map { try JSONDecoder().decode([Sense].self, from: $0) } ?? []
        guard !input.examples.isEmpty, !input.entries.isEmpty,
              !Self.normalize(input.title).isEmpty, !Self.normalize(input.version).isEmpty
        else { throw ReadingError.invalidContent }
        var byID = [String: Sense]()
        var dictionary = [String: [Sense]]()
        var keys = [String]()
        for sense in input.entries + extra {
            let key = Self.normalize(sense.term)
            guard !key.isEmpty, !sense.id.isEmpty, !Self.normalize(sense.meaning).isEmpty
            else { throw ReadingError.invalidContent }
            guard byID.updateValue(sense, forKey: sense.id) == nil else { throw ReadingError.duplicateID }
            if dictionary[key] == nil { keys.append(key) }
            dictionary[key, default: []].append(sense)
        }
        var seen = Set<String>()
        var values = [Line]()
        for example in input.examples {
            guard !example.id.isEmpty else { throw ReadingError.invalidContent }
            guard seen.insert(example.id).inserted else { throw ReadingError.duplicateID }
            guard let sense = byID[example.sense],
                  Self.normalize(example.surface) == Self.normalize(sense.term)
            else { throw ReadingError.invalidReference }
            let anchor = try SourceAnchor(revision: input.version, sentence: example.id,
                                          text: example.text, surface: example.surface,
                                          occurrence: example.occurrence)
            guard let span = anchor.resolve(revision: input.version, sentence: example.id, text: example.text)
            else { throw ReadingError.selectionNotFound }
            values.append(Line(id: example.id, anchor: anchor, sense: sense,
                               prefix: String(example.text[..<span.lowerBound]),
                               marked: String(example.text[span]), suffix: String(example.text[span.upperBound...])))
        }
        title = input.title
        lines = values
        terms = keys
        index = dictionary
        if let exam { catalog = try ExamCatalog(data:exam,reading:self) }
    }
}
