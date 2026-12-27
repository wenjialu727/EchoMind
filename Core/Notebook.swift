import Foundation

public struct Mark: Identifiable, Codable, Equatable, Sendable {
    public let source: SourceAnchor
    public let sense: Sense
    public var id: SourceAnchor { source }
}

public struct Card: Identifiable, Equatable, Sendable {
    public let sense: Sense
    public let sources: [SourceAnchor]
    public var id: String { sense.id }
}

public struct Attempt: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let senseID: String
    public let source: SourceAnchor?
    public let detail: StudyDetail?
    public let date: Date
    public let next: Date
    public let streak: Int
    public let success: Bool
    public let choice: String?
}

public struct Question: Identifiable, Equatable, Sendable {
    public let mark: Mark
    public let choices: [Sense]
    public var id: String { mark.sense.id }
    public var recall: Bool { choices.isEmpty }
}

public enum Answer: Sendable {
    case choice(String)
    case recall(Bool)
}

public struct Notebook: Codable, Equatable, Sendable {
    private var schema = 1
    public private(set) var versions: [Revision] = []
    public private(set) var marks: [Mark] = []
    public internal(set) var attempts: [Attempt] = []
    public internal(set) var study: StudyState?
    public internal(set) var media: [String:MaterialMedia]?

    public init() {}

    public var latest: [Revision] {
        var seen = Set<String>()
        return versions.reversed().filter { seen.insert($0.document).inserted }
    }

    public func history(_ document: String) -> [Revision] {
        versions.reversed().filter { $0.document == document }
    }

    public func revision(_ id: String) -> Revision? { versions.last { $0.id == id } }

    private static func suggestedTitle(_ text: String) -> String {
        let first = Sentence.split(text).first(where: { !$0.words.isEmpty })?.text ?? text
        let parts = first.split(whereSeparator: \.isWhitespace)
        let line = parts.joined(separator: " ")
        if line.count <= 32 { return line }
        var short = ""
        for piece in parts {
            let next = short.isEmpty ? String(piece) : short + " " + piece
            if next.count > 31 { break }
            short = next
        }
        return short.isEmpty ? "英文材料" : short + "…"
    }

    @discardableResult
    public mutating func save(title: String, body: String, editing original: Revision? = nil,
                              now: Date = Date(), origin: ImportKind? = nil, document: String = UUID().uuidString) throws -> Revision {
        if original == nil && versions.contains(where:{ $0.document == document }) { throw StudyError.stale }
        _ = try TextImport.validate(body)
        let input = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = input.isEmpty ? Self.suggestedTitle(body) : input
        if let base = original {
            guard versions.last(where: { $0.document == base.document }) == base else { throw StudyError.stale }
            guard name != base.title || !base.body.utf8.elementsEqual(body.utf8) else { throw StudyError.noChange }
        }
        let new = Revision(id: UUID().uuidString, document: original?.document ?? document,
                           number: (original?.number ?? 0) + 1, title: name, body: body, created: now,
                           origin:original?.origin ?? origin)
        versions.append(new)
        return new
    }

    public var cards: [Card] {
        let groups = Dictionary(grouping: marks, by: { $0.sense.id })
        var used = Set<String>()
        return marks.reversed().compactMap { mark in
            guard used.insert(mark.sense.id).inserted, let group = groups[mark.sense.id] else { return nil }
            return Card(sense: mark.sense, sources: group.reversed().map(\.source))
        }
    }

    public func candidates(_ term: String, using dictionary: Reading) -> [Sense] {
        var result = dictionary.lookup(term)
        let key = Reading.normalize(term)
        // Show the same snapshot we will actually store, even if an updated
        // dictionary now supplies a different gloss or clue for this ID.
        if !attempts.isEmpty {
            var outstanding = Set(result.map(\.id))
            for row in attempts.reversed() where outstanding.contains(row.senseID) {
                guard let saved = row.detail?.sense, Reading.normalize(saved.term) == key,
                      let index = result.firstIndex(where: { $0.id == saved.id }) else { continue }
                result[index] = saved
                outstanding.remove(saved.id)
                if outstanding.isEmpty { break }
            }
        }
        var seen = Set<String>()
        for mark in marks where seen.insert(mark.sense.id).inserted && Reading.normalize(mark.sense.term) == key {
            if let i = result.firstIndex(where: { $0.id == mark.sense.id }) {
                result[i] = mark.sense
            } else {
                result.append(mark.sense)
            }
        }
        return result
    }

    public func at(_ source: SourceAnchor) -> Mark? { marks.first { $0.source == source } }

    private mutating func put(_ sense: Sense, at source: SourceAnchor) throws {
        guard revision(source.revision)?.resolves(source) == true,
              Reading.normalize(source.selected) == Reading.normalize(sense.term) else { throw StudyError.stale }
        if let saved = marks.first(where: { $0.sense.id == sense.id }), saved.sense != sense {
            throw StudyError.senseConflict
        }
        if at(source)?.sense.id == sense.id { return }
        marks.removeAll { $0.source == source }
        marks.append(Mark(source: source, sense: sense))
    }

    public mutating func confirm(_ id: String, at source: SourceAnchor, using dictionary: Reading) throws {
        guard let selected = candidates(source.selected, using: dictionary).first(where: { $0.id == id })
        else { throw StudyError.meaning }
        try put(selected, at: source)
    }

    public mutating func define(_ meaning: String, at source: SourceAnchor, using dictionary: Reading) throws {
        let clean = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 100 else { throw StudyError.meaning }
        let term = Reading.normalize(source.selected)
        // Restoring the same personal answer at this exact anchor takes precedence
        // over an unrelated active card. Never rewrite attempts or merge histories.
        var previous: Sense?
        var ambiguous = false
        for row in attempts.reversed() where row.senseID.hasPrefix("personal.") {
            guard let saved = row.detail?.sense, saved.term == term, saved.meaning == clean else { continue }
            if row.source == source { try put(saved,at:source); return }
            if let first = previous, first.id != saved.id { ambiguous = true }
            previous = saved
        }
        if let match = candidates(term, using: dictionary).first(where: { $0.meaning == clean }) {
            try put(match, at: source)
            return
        }
        // The last mark can be absent while another occurrence is being edited.
        // Reuse only an unambiguous exact (surface, personal gloss) pair.
        if !ambiguous, let previous {
            try put(previous,at:source)
            return
        }
        try put(Sense(id: "personal." + UUID().uuidString, term: term,
                      part: "自填", meaning: clean, clue: ""), at: source)
    }

    public mutating func unmark(_ source: SourceAnchor) {
        marks.removeAll { $0.source == source }
    }

    public func due(on date: Date, calendar: Calendar = .current) -> [Card] {
        let end = calendar.startOfDay(for: date)
        var latest = [String: Attempt]()
        for row in attempts { latest[row.senseID] = row }
        let waiting = cards.filter { card in
            guard let row = latest[card.id] else { return true }
            return row.next <= end && !calendar.isDate(row.date, inSameDayAs: date)
        }
        return waiting.sorted { (latest[$0.id]?.next ?? .distantFuture) < (latest[$1.id]?.next ?? .distantFuture) }
    }

    public func question(for id: String, using dictionary: Reading, on date: Date,
                         calendar: Calendar = .current) throws -> Question {
        guard let card = due(on: date, calendar: calendar).first(where: { $0.id == id }),
              let source = card.sources.first else { throw StudyError.recorded }
        let options = dictionary.lookup(card.sense.term)
        // Dictionary glosses may overlap. Only use authored, distinct distractors in quizzes.
        let qualified = Question.canChoose(options,target:id)
        return Question(mark: Mark(source: source, sense: card.sense), choices: qualified ? options.shuffled() : [])
    }

    @discardableResult
    public mutating func submit(_ answer: Answer, for question: Question, on date: Date,
                                calendar: Calendar = .current) throws -> Attempt {
        guard at(question.mark.source)?.sense.id == question.id else { throw StudyError.stale }
        guard due(on: date, calendar: calendar).contains(where: { $0.id == question.id }) else {
            throw StudyError.recorded
        }
        let success: Bool
        let choice: String?
        switch answer {
        case .choice(let id):
            guard question.choices.contains(where: { $0.id == id }) else { throw StudyError.meaning }
            success = id == question.id
            choice = id
        case .recall(let known):
            guard question.recall else { throw StudyError.meaning }
            success = known
            choice = nil
        }
        return try record(senseID:question.id,source:question.mark.source,success:success,
                          choice:choice,detail:nil,date:date,calendar:calendar)
    }

    // On load check all anchors. During an update, unchanged marks on
    // unchanged revisions were already checked when the file was opened.
    fileprivate func validateMarks(previous: Notebook? = nil) throws {
        var byID = [String: Sense]()
        var unchanged = [SourceAnchor: Sense]()
        if let old = previous {
            for mark in old.marks {
                unchanged[mark.source] = mark.sense
                byID[mark.sense.id] = mark.sense
            }
        }
        var sources = Set<SourceAnchor>()
        var toCheck = [String: [SourceAnchor]]()
        for mark in marks {
            let sense = mark.sense
            guard sources.insert(mark.source).inserted, !sense.meaning.isEmpty else { throw StudyError.damaged }
            if let old = byID[sense.id], old != sense {
                throw previous == nil ? StudyError.damaged : StudyError.senseConflict
            }
            byID[sense.id] = sense
            if unchanged[mark.source] != sense {
                guard Reading.normalize(mark.source.selected) == Reading.normalize(sense.term)
                else { throw StudyError.damaged }
                toCheck[mark.source.revision, default: []].append(mark.source)
            }
        }
        for (id, group) in toCheck {
            guard let v = revision(id) else { throw StudyError.damaged }
            let lines = v.sentences
            guard group.allSatisfy({ v.resolves($0, in: lines) }) else { throw StudyError.damaged }
        }
    }

    func validate() throws {
        for (key,asset) in media ?? [:] {
            guard let kind = versions.first(where:{ $0.document == key })?.origin, asset.valid(for:kind)
            else { throw StudyError.damaged }
        }
        guard schema == 1, Set(versions.map(\.id)).count == versions.count else { throw StudyError.damaged }
        var counts = [String:Int]()
        for v in versions {
            counts[v.document, default: 0] += 1
            guard counts[v.document] == v.number, !v.body.isEmpty else { throw StudyError.damaged }
        }
        try validateMarks()
        for row in attempts {
            guard row.source.map({ revision($0.revision) != nil }) ?? (row.detail != nil),
                  row.detail.map({ $0.sense.id == row.senseID }) ?? true,
                  row.next > row.date, (0...5).contains(row.streak)
            else { throw StudyError.damaged }
        }
        guard study?.plan?.valid != false, Set(attempts.map(\.id)).count == attempts.count else { throw StudyError.damaged }
    }
}

/// Single-writer store. Publish a new state only after its atomic replacement succeeds.
public struct NotebookFile: Sendable {
    public let url: URL
    public private(set) var book: Notebook
    public init(url: URL) throws {
        self.url = url
        do {
            let bytes = try Data(contentsOf: url)
            book = try JSONDecoder().decode(Notebook.self, from: bytes)
            try book.validate()
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            book = Notebook()
        } catch {
            throw StudyError.damaged
        }
    }

    @discardableResult
    public mutating func update<T>(_ change: (inout Notebook) throws -> T) throws -> T {
        var candidate = book
        let output = try change(&candidate)
        guard candidate != book else { return output }
        if candidate.marks != book.marks {
            try candidate.validateMarks(previous: book)
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(candidate).write(to: url, options: [.atomic])
        book = candidate
        return output
    }
}
