import Foundation

public enum Response: Sendable {
    case rating(Rating)
    case choice(String)
    case recall(Bool)
    case spelling(String)
    case giveUp
}

public struct Lesson: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let item: StudyItem
    public let format: TestFormat
    public let date: Date
    public let drill: Drill?
    public let options: [Sense]
    public private(set) var hinted = false
    public private(set) var revealed = false
    private var previouslyRevealed: Bool?
    public var answerSeen: Bool { previouslyRevealed == true }
    public var canGiveUp: Bool { format == .choice || format == .spelling }

    init(item: StudyItem, using reading: Reading, date: Date, drill: Drill?, spell: Bool) {
        self.id = UUID().uuidString
        self.item = item
        self.date = date
        self.drill = drill
        let candidates = reading.lookup(item.sense.term)
        if drill == nil && item.fresh {
            format = .introduction
            options = []
        } else if spell {
            format = .spelling
            options = []
        } else if item.source != nil && candidates.contains(item.sense)
                    && Question.canChoose(candidates, target:item.id) {
            format = .choice
            options = candidates.shuffled()
        } else {
            format = .recall
            options = []
        }
    }

    mutating func showHelp() {
        if format == .introduction || format == .recall { revealed = true }
        else { hinted = true }
    }

    mutating func restoreHelp() { hinted = true }

    mutating func restoreReveal() {
        if canGiveUp { previouslyRevealed = true }
    }

    public var hint: String {
        if format == .spelling {
            let parts: [Substring] = item.sense.term.split(separator:" ")
            return parts.map { word in
                String(word.first ?? "_") + String(repeating:"·",count:max(0,word.count-1))
            }.joined(separator:" ")
        }
        return item.sense.part + "  ·  " + String(item.sense.meaning.prefix(1)) + "…"
    }

    /// Hide every copy of the tested expression, not just the occurrence that
    /// was bookmarked. Never mutate the stored quote or its UTF-16 offsets.
    public var spellingPrompt: String? {
        guard format == .spelling, let source = item.source,
              source.resolve(revision:source.revision,sentence:source.sentence,text:source.snapshot) != nil,
              Reading.normalize(source.selected) == Reading.normalize(item.sense.term) else { return nil }
        let sentence = source.snapshot.precomposedStringWithCanonicalMapping
        guard let masked = maskedText(sentence), masked != sentence else { return nil }
        return masked
    }

    /// A learner may have copied the English expression into a personal gloss.
    /// Mask only the pre-answer display; never edit their saved text.
    public var spellingMeaning: String {
        guard format == .spelling else { return item.sense.meaning }
        return maskedText(item.sense.meaning.precomposedStringWithCanonicalMapping) ?? "______"
    }

    private func maskedText(_ sentence: String) -> String? {
        let parts = Reading.normalize(item.sense.term).split(separator:" ").map {
            NSRegularExpression.escapedPattern(for:String($0)).replacingOccurrences(of:"'",with:"['’]")
        }
        guard !parts.isEmpty else { return nil }
        let pattern = #"(?<![\p{Latin}\p{M}])"# + parts.joined(separator:#"\s+"#) + #"(?![\p{Latin}\p{M}])"#
        guard let regex = try? NSRegularExpression(pattern:pattern,options:.caseInsensitive) else { return nil }
        return regex.stringByReplacingMatches(in:sentence,range:NSRange(sentence.startIndex...,in:sentence),
                                               withTemplate:"______")
    }

    public func example(in reading: Reading) -> String? {
        if let source = item.source { return source.snapshot }
        if let sample = reading.lines.first(where:{ $0.sense.id == item.id }) { return sample.anchor.snapshot }
        return item.sense.clue.hasSuffix(".") ? item.sense.clue : nil
    }
}

extension Question {
    static func canChoose(_ options: [Sense], target: String) -> Bool {
        options.count > 1 && options.allSatisfy { !$0.id.hasPrefix("dict.") }
        && options.contains(where: { $0.id == target })
        && Set(options.map(\.meaning)).count == options.count
    }
}

public struct StudyResult: Codable, Equatable, Sendable {
    public let success: Bool
    public let picked: String?
    public let attempt: Attempt?
    public internal(set) var gaveUp: Bool?
}

/// A page of the current practice pool. A different pool gets fresh ranges.
public struct PracticeBatch: Sendable {
    private static let size = 30
    public let items: [StudyItem]
    public let page: Int
    public let total: Int
    public let pageCount: Int
    public var hasNext: Bool { page >= 0 && page < pageCount - 1 }
    public var rangeLabel: String { rangeLabel(for:page) }

    public func rangeLabel(for index: Int) -> String {
        guard (0..<pageCount).contains(index) else { return "" }
        let first = index * Self.size + 1, last = min(total,first + Self.size - 1)
        return first == last ? String(first) : "\(first)–\(last)"
    }

    init(pool: [StudyItem], page: Int) {
        self.total = pool.count
        self.page = page
        self.pageCount = (pool.count + Self.size - 1) / Self.size
        if (0..<pageCount).contains(page) {
            items = Array(pool.dropFirst(page * Self.size).prefix(Self.size))
        } else {
            items = []
        }
    }
}

extension Notebook {
    public func practiceItems(_ kind: Drill, using reading: Reading, on date: Date,
                              calendar: Calendar = .current) -> [StudyItem] {
        let daily = agenda(using:reading.catalog,on:date,calendar:calendar)
        let book = plan.flatMap { $0.mode == .personal ? nil : $0.book }
        let personal = Dictionary(uniqueKeysWithValues:cards.map { ($0.id,$0) })
        func restore(_ row: Attempt) -> StudyItem? {
            guard study?.paused.contains(row.senseID) != true else { return nil }
            let card = personal[row.senseID]
            let inBook = book.map { reading.catalog.contains(row.senseID,in:$0) } ?? false
            guard inBook || (plan?.mode != .exam && card != nil) else { return nil }
            // A legacy answer can outlive its last bookmark. Only an exact,
            // active book ID can supply the missing snapshot.
            guard let sense = row.detail?.sense ?? card?.sense ?? book.flatMap({ selected in
                reading.catalog.entries(selected).first { $0.id == row.senseID }
            }) else { return nil }
            let previous = row.source.flatMap { at($0)?.sense.id == row.senseID ? $0 : nil }
            return StudyItem(sense:sense,source:plan?.mode == .exam ? nil : (previous ?? card?.sources.first),
                             inBook:inBook,fresh:false)
        }
        switch kind {
        case .weak:
            let latest = historyBySense
            return daily.weak.compactMap { latest[$0.id].flatMap(restore) }
        case .today: return daily.today.reversed().compactMap(restore)
        case .spelling:
            var seen = Set<String>()
            let prior = attempts.reversed().compactMap(restore)
            let saved = plan?.mode == .exam ? [] : cards.compactMap { card -> StudyItem? in
                guard study?.paused.contains(card.id) != true else { return nil }
                return StudyItem(sense:card.sense,source:card.sources.first,inBook:false,fresh:false)
            }
            return (prior + saved).filter { seen.insert($0.id).inserted }
        }
    }

    /// Commit just the prompt that is about to be displayed, never an entire
    /// batch. Opening a drill does not count as an exercise or a formal answer.
    public mutating func practice(_ item: StudyItem, kind: Drill, using reading: Reading, on date: Date,
                                  calendar: Calendar = .current) -> Lesson {
        let lesson = Lesson(item:item,using:reading,date:date,drill:kind,spell:kind == .spelling)
        // An already completed item cannot be formally tested again today.
        if let last = attempts.last(where:{ $0.senseID == item.id }),
           last.next > calendar.startOfDay(for:date) || calendar.isDate(last.date,inSameDayAs:date) {
            return lesson
        }
        if study == nil { study = StudyState() }
        study?.rememberDisplay(lesson)
        return lesson
    }

    public func practiceBatch(_ kind: Drill, using reading: Reading, on date: Date, page: Int = 0,
                              calendar: Calendar = .current) -> PracticeBatch {
        PracticeBatch(pool:practiceItems(kind,using:reading,on:date,calendar:calendar),page:page)
    }

    /// Persist the actual question and shuffled options before presenting them.
    public mutating func begin(using reading: Reading, on date: Date, calendar: Calendar = .current) throws -> Lesson {
        let daily = agenda(using:reading.catalog,on:date,calendar:calendar)
        var lesson: Lesson
        if daily.resumed, let saved = study?.pending {
            lesson = saved
        } else {
            guard let head = daily.queue.first else { throw PlanError.empty }
            lesson = Lesson(item:head,using:reading,date:date,drill:nil,spell:plan?.spelling == true)
            if study == nil { study = StudyState() }
            study?.discardPending()
        }
        applyExposure(to:&lesson,calendar:calendar)
        study?.pending = lesson
        return lesson
    }

    private mutating func applyExposure(to lesson: inout Lesson, calendar: Calendar) {
        guard lesson.canGiveUp else { return }
        if study?.answerWasVisible(for:lesson,calendar:calendar) == true { lesson.restoreReveal() }
        if let helped = study?.helpDay, calendar.isDate(helped,inSameDayAs:lesson.date),
           study?.assisted?.contains(lesson.item.id) == true {
            lesson.restoreHelp()
        }
    }

    public mutating func help(_ lesson: Lesson, on date: Date, calendar: Calendar = .current) throws -> Lesson {
        guard calendar.isDate(lesson.date,inSameDayAs:date),
              lesson.drill != nil || study?.pending == lesson else { throw PlanError.changed }
        var changed = lesson
        changed.showHelp()
        if changed.hinted {
            if study?.helpDay.map({ calendar.isDate($0,inSameDayAs:date) }) != true {
                study?.helpDay = date
                study?.assisted = []
            }
            study?.assisted?.insert(lesson.item.id)
        } else if lesson.drill != nil && changed.revealed {
            study?.rememberDisplay(changed)
        }
        if lesson.drill == nil { study?.pending = changed }
        return changed
    }

    @discardableResult
    public mutating func finish(_ value: Response, lesson: Lesson, on date: Date,
                                calendar: Calendar = .current) throws -> StudyResult {
        let item = lesson.item, sense = item.sense
        guard calendar.isDate(lesson.date,inSameDayAs:date), study?.paused.contains(item.id) != true else {
            throw PlanError.changed
        }
        if let source = item.source, at(source)?.sense != sense { throw PlanError.changed }
        let last = attempts.last(where:{ $0.senseID == item.id })
        if lesson.drill == nil {
            guard study?.pending == lesson else { throw PlanError.changed }
            if let last, last.next > calendar.startOfDay(for:date) || calendar.isDate(last.date,inSameDayAs:date) {
                throw StudyError.recorded
            }
            if item.fresh {
                let count = attempts.filter { $0.isNew && calendar.isDate($0.date,inSameDayAs:date) }.count
                guard count < (plan?.limit ?? 0) else { throw PlanError.changed }
            }
        }
        var choice: String?, picked: String?, rating: Rating?, typed: String?
        var gaveUp: Bool?
        let success: Bool
        switch (lesson.format,value) {
        case (.introduction,.rating(let response)):
            guard lesson.revealed else { throw PlanError.reveal }
            rating = response
            success = response == .known
        case (.choice,.choice(let selected)):
            guard let match = lesson.options.first(where:{ $0.id == selected }) else { throw StudyError.meaning }
            choice = match.id
            picked = match.meaning
            success = match.id == item.id
        case (.recall,.recall(let correct)):
            guard lesson.revealed else { throw PlanError.reveal }
            success = correct
        case (.spelling,.spelling(let spelling)):
            let normalized = Reading.normalize(spelling)
            guard !normalized.isEmpty, normalized.count <= max(200,sense.term.count) else { throw StudyError.meaning }
            typed = normalized
            picked = normalized
            success = normalized == Reading.normalize(sense.term)
        case (.choice,.giveUp), (.spelling,.giveUp):
            gaveUp = true
            success = false
        default: throw StudyError.meaning
        }
        if lesson.drill != nil {
            guard study?.exercises.contains(where:{ $0.lessonID == lesson.id }) != true else { throw StudyError.recorded }
            if study == nil { study = StudyState() }
            study?.exercises.append(Exercise(lessonID:lesson.id,senseID:item.id,date:date,success:success,
                                            hinted:lesson.hinted,format:lesson.format,attemptID:last?.id,gaveUp:gaveUp))
            return StudyResult(success:success,picked:picked,attempt:nil,gaveUp:gaveUp)
        }
        // A caller may keep a pending question while practicing. Recheck the
        // exposure at grading even when begin() wasn't called to resume it.
        var graded = lesson
        applyExposure(to:&graded,calendar:calendar)
        let detail = StudyDetail(sense:sense,format:lesson.format,rating:rating,hinted:graded.hinted,typed:typed,
                                 gaveUp:gaveUp,answerSeen:graded.answerSeen ? true : nil)
        let row = try record(senseID:item.id,source:item.source,success:success,choice:choice,detail:detail,
                             date:date,calendar:calendar)
        study?.pending = nil
        return StudyResult(success:success,picked:picked,attempt:row,gaveUp:gaveUp)
    }

    mutating func record(senseID: String, source: SourceAnchor?, success: Bool, choice: String?,
                         detail: StudyDetail?, date: Date, calendar: Calendar) throws -> Attempt {
        let previous = attempts.last { $0.senseID == senseID }?.streak ?? 0
        let advance = success && detail?.assisted != true
        let level = advance ? min(previous + 1,5) : 0
        let gap = (plan?.pace ?? .regular).days[max(0,level-1)]
        guard let next = calendar.date(byAdding:.day,value:gap,to:calendar.startOfDay(for:date))
        else { throw StudyError.stale }
        let row = Attempt(id:UUID().uuidString,senseID:senseID,source:source,detail:detail,
                          date:date,next:next,streak:level,success:success,choice:choice)
        attempts.append(row)
        return row
    }
}
