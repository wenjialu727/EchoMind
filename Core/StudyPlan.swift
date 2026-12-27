import Foundation

public enum ExamBook: String, CaseIterable, Codable, Sendable {
    case basic, advanced, combined

    public var title: String {
        switch self {
        case .basic: return "四级精选"
        case .advanced: return "六级增补"
        case .combined: return "四六级综合"
        }
    }

    public var label: String {
        switch self {
        case .basic: return "CET-4"
        case .advanced: return "CET-6"
        case .combined: return "CET-4 + 6"
        }
    }
}

public struct ExamCatalog: Sendable {
    private var books: [ExamBook:[Sense]] = [:]
    private var ids: [ExamBook:Set<String>] = [:]
    public func entries(_ book: ExamBook) -> [Sense] { books[book] ?? [] }
    public func contains(_ id: String, in book: ExamBook) -> Bool { ids[book]?.contains(id) == true }
    public func count(_ book: ExamBook) -> Int { books[book]?.count ?? 0 }

    init() {}
    init(data: Data, reading: Reading) throws {
        struct Input: Decodable { let basic: [String]; let extensionWords: [String] }
        let input = try JSONDecoder().decode(Input.self,from:data)
        var seen = Set<String>()
        func resolve(_ words: [String]) throws -> [Sense] {
            try words.map { key in
                guard let sense = reading.lookup(key).first, sense.term == key, seen.insert(key).inserted
                else { throw ReadingError.invalidReference }
                return sense
            }
        }
        let a = try resolve(input.basic), b = try resolve(input.extensionWords)
        var union = [Sense]()
        for i in 0..<max(a.count,b.count) {
            if i < a.count { union.append(a[i]) }
            if i < b.count { union.append(b[i]) }
        }
        books = [.basic:a,.advanced:b,.combined:union]
        ids = books.mapValues { Set($0.map(\.id)) }
    }
}

public enum PlanMode: String, CaseIterable, Codable, Sendable {
    case personal, exam, mixed
    public var title: String {
        switch self {
        case .personal: return "仅生词本"
        case .exam: return "仅词书"
        case .mixed: return "混合学习"
        }
    }
}

public enum Pace: String, CaseIterable, Codable, Sendable {
    case regular, intensive
    public var days: [Int] { self == .regular ? [1,3,7,14,30] : [1,2,4,7,15] }
    public var title: String { self == .regular ? "稳步" : "考前" }
}

public struct StudyPlan: Codable, Equatable, Sendable {
    public var mode: PlanMode
    public var book: ExamBook
    public var limit: Int
    public var preferred: Int
    public var pace: Pace
    public var spelling: Bool

    public init(mode: PlanMode = .mixed, book: ExamBook = .basic, limit: Int = 10, preferred: Int = 3,
                pace: Pace = .regular, spelling: Bool = false) {
        self.mode = mode
        self.book = book
        self.limit = limit
        self.preferred = preferred
        self.pace = pace
        self.spelling = spelling
    }
    public var valid: Bool { (0...100).contains(limit) && (0...limit).contains(preferred) }
}

public struct StudyState: Codable, Equatable, Sendable {
    public internal(set) var plan: StudyPlan?
    public internal(set) var pending: Lesson?
    // A plan edit may replace the question. Help already used today still counts.
    var helpDay: Date?
    var assisted: Set<String>?
    // Keep the two sides separate: seeing the English prompt only helps a
    // spelling test, and a spelling prompt gives away the target meaning.
    var revealedAt: [String:Date]?
    var termShownAt: [String:Date]?
    var glossShownAt: [String:Date]?
    public internal(set) var paused = Set<String>()
    public internal(set) var exercises: [Exercise] = []
    public init() {}

    mutating func discardPending() {
        guard let pending else { return }
        if pending.revealed {
            if revealedAt == nil { revealedAt = [:] }
            revealedAt?[pending.item.id] = pending.date
        } else if pending.format == .spelling {
            if glossShownAt == nil { glossShownAt = [:] }
            glossShownAt?[pending.item.id] = pending.date
        } else {
            if termShownAt == nil { termShownAt = [:] }
            termShownAt?[pending.item.id] = pending.date
        }
        self.pending = nil
    }

    mutating func answerWasVisible(for lesson: Lesson, calendar: Calendar) -> Bool {
        func today(_ entries: [String:Date]?) -> [String:Date]? {
            guard let entries else { return nil }
            let current = entries.filter { calendar.isDate($0.value,inSameDayAs:lesson.date) }
            return current.isEmpty ? nil : current
        }
        revealedAt = today(revealedAt)
        termShownAt = today(termShownAt)
        glossShownAt = today(glossShownAt)
        let id = lesson.item.id
        switch lesson.format {
        case .spelling: return revealedAt?[id] != nil || termShownAt?[id] != nil
        case .choice: return revealedAt?[id] != nil || glossShownAt?[id] != nil
        case .recall, .introduction: return false
        }
    }
}

public enum Rating: String, CaseIterable, Codable, Sendable {
    case unknown, unsure, known
    public var title: String {
        switch self {
        case .unknown: return "不认识"
        case .unsure: return "模糊"
        case .known: return "认识"
        }
    }
}

public enum TestFormat: String, Codable, Sendable {
    case introduction, choice, recall, spelling

    public var title: String {
        switch self {
        case .introduction: return "新词学习"
        case .choice: return "原句辨义"
        case .recall: return "主动回忆"
        case .spelling: return "拼写练习"
        }
    }
}

public enum Drill: String, CaseIterable, Codable, Sendable {
    case weak, today, spelling
    public var title: String {
        switch self {
        case .weak: return "错词巩固"
        case .today: return "今日回顾"
        case .spelling: return "拼写加练"
        }
    }
}

public struct StudyDetail: Codable, Equatable, Sendable {
    public let sense: Sense
    public let format: TestFormat
    public let rating: Rating?
    public let hinted: Bool
    public let typed: String?
    public internal(set) var gaveUp: Bool?
    public internal(set) var answerSeen: Bool?
    public var assisted: Bool { hinted || answerSeen == true }
}

public struct Exercise: Codable, Equatable, Sendable {
    public let lessonID: String
    public let senseID: String
    public let date: Date
    public let success: Bool
    public let hinted: Bool
    public let format: TestFormat
    public let attemptID: String?
    public internal(set) var gaveUp: Bool?
}

extension Attempt {
    public var isNew: Bool { detail?.format == .introduction }
    public var weak: Bool { !success || detail?.assisted == true }
    public var independent: Bool { !isNew && !weak && (choice != nil || detail?.format == .spelling) }
    public var title: String {
        if detail?.gaveUp == true { return "未掌握" }
        if let rating = detail?.rating { return rating.title }
        if detail?.answerSeen == true { return success ? "揭晓后答对" : "揭晓后未通过" }
        if detail?.hinted == true { return success ? "提示后答对" : "提示后未通过" }
        if detail?.format == .spelling { return success ? "拼写正确" : "拼写错误" }
        if choice == nil { return success ? "自评记得" : "自评待巩固" }
        return success ? "独立答对" : "答错"
    }
}

public struct StudyItem: Identifiable, Codable, Equatable, Sendable {
    public let sense: Sense
    public let source: SourceAnchor?
    public let inBook: Bool
    public let fresh: Bool
    public var id: String { sense.id }
    public var label: String {
        if source != nil { return inBook ? "生词本 + 词书" : "我的生词本" }
        return "考试词书"
    }
}

public struct Agenda: Sendable {
    public let due: [StudyItem]
    public let fresh: [StudyItem]
    public let today: [Attempt]
    public let weak: [StudyItem]
    public let practiced: Int
    public let corrected: Int
    public let covered: Int
    public let total: Int
    public let canRecap: Bool
    public let canSpell: Bool
    public let resumed: Bool
    fileprivate let spellingTerms: Set<String>
    public func hidesForSpelling(_ term: String) -> Bool {
        !spellingTerms.isEmpty && spellingTerms.contains(Reading.normalize(term))
    }
    public var nextPreview: String? {
        guard let item = due.first ?? fresh.first else { return nil }
        let title = hidesForSpelling(item.sense.term) ? TestFormat.spelling.title : item.sense.term
        return "下一项 · \(title) · \(item.label)"
    }
    public var queue: [StudyItem] { due + fresh }
    public var learned: Int { today.filter(\.isNew).count }
    public var reviewed: Int { today.count - learned }
}

public enum PlanError: String, LocalizedError {
    case invalid = "请检查词书与每日目标。个人优先名额不能超过新学上限。"
    case changed = "日期、计划或收藏已变化，请返回今日学习重新开始。"
    case empty = "当前没有可学习的项目。"
    case reveal = "请先揭晓并核对词义。"
    public var errorDescription: String? { rawValue }
}

extension Notebook {
    public var plan: StudyPlan? { study?.plan }

    public mutating func configure(_ value: StudyPlan?, using catalog: ExamCatalog) throws {
        if let value {
            guard value.valid, value.mode == .personal || catalog.count(value.book) > 0 else { throw PlanError.invalid }
        }
        if value == plan { return }
        if study == nil { study = StudyState() }
        study?.plan = value
        study?.discardPending()
    }

    public mutating func pause(_ id: String, paused: Bool) {
        if study == nil { study = StudyState() }
        if paused { study?.paused.insert(id) } else { study?.paused.remove(id) }
        if study?.pending?.item.id == id { study?.discardPending() }
    }

    public var historyBySense: [String:Attempt] {
        Dictionary(attempts.map { ($0.senseID,$0) },uniquingKeysWith:{ _,new in new })
    }

    /// One book entry targets one sense. Unrelated meanings under the same headword stay independent.
    public func agenda(using catalog: ExamCatalog, on date: Date, calendar: Calendar = .current) -> Agenda {
        let start = calendar.startOfDay(for:date)
        let selected = plan.flatMap { $0.mode == .personal ? nil : $0.book }
        let words = selected.map { catalog.entries($0) } ?? []
        let personal = plan?.mode == .exam ? [] : cards
        let previous = historyBySense
        let paused = study?.paused ?? []
        let today = attempts.filter { calendar.isDate($0.date,inSameDayAs:date) }
        let exercises = (study?.exercises ?? []).filter { calendar.isDate($0.date,inSameDayAs:date) }
        let failed = Set(today.filter(\.weak).map(\.id))
        let corrected = Set(exercises.compactMap { row -> String? in
            guard row.success, let id = row.attemptID, failed.contains(id) else { return nil }
            return id
        }).count
        let studied = today.filter(\.isNew)
        let remaining = max(0,(plan?.limit ?? 0) - studied.count)
        let reserved = max(0,(plan?.preferred ?? 0) - studied.filter { $0.source != nil }.count)
        var seen = Set<String>(), active = [String:StudyItem]()
        var personalNew = [StudyItem](), examNew = [StudyItem](), waiting = [StudyItem](), weak = [StudyItem]()
        var covered = 0
        func collect(_ sense: Sense, _ sources: [SourceAnchor], inBook: Bool) {
            guard !paused.contains(sense.id), seen.insert(sense.id).inserted else { return }
            let last = previous[sense.id]
            var source = sources.first
            if let old = last?.source, let i = sources.firstIndex(of:old), sources.count > 1 {
                source = sources[(i+1) % sources.count]
            }
            let item = StudyItem(sense:sense,source:source,inBook:inBook,fresh:last == nil && plan != nil)
            active[item.id] = item
            if let last {
                if last.weak { weak.append(item) }
                guard last.next <= start, !calendar.isDate(last.date,inSameDayAs:date) else { return }
                waiting.append(item)
            } else if plan == nil {
                waiting.append(item)
            } else if !sources.isEmpty {
                personalNew.append(item)
            } else if examNew.count < remaining {
                examNew.append(item)
            }
        }
        for card in personal {
            collect(card.sense,card.sources,inBook:selected.map { catalog.contains(card.id,in:$0) } ?? false)
        }
        let first = min(reserved,personalNew.count)
        let priority = Set(personalNew.prefix(first).map(\.id))
        let pendingID = study?.pending?.item.id
        for word in words {
            if previous[word.id] != nil { covered += 1 }
            if previous[word.id] == nil && examNew.count >= remaining && pendingID != word.id { continue }
            if let match = active[word.id], match.fresh, !priority.contains(match.id), examNew.count < remaining {
                examNew.append(match)
            }
            collect(word,[],inBook:true)
        }
        waiting.sort { a,b in
            let x = previous[a.id], y = previous[b.id]
            if x?.next != y?.next { return (x?.next ?? .distantFuture) < (y?.next ?? .distantFuture) }
            if x?.weak != y?.weak { return x?.weak == true }
            if (x?.detail?.rating == .unsure) != (y?.detail?.rating == .unsure) {
                return x?.detail?.rating != .unsure
            }
            return a.source != nil && b.source == nil
        }
        weak.sort { (previous[$0.id]?.date ?? .distantPast) > (previous[$1.id]?.date ?? .distantPast) }
        var ordered: [StudyItem] = Array(personalNew.prefix(first))
        ordered.append(contentsOf:examNew)
        ordered.append(contentsOf:personalNew.dropFirst(first))
        var used = Set<String>()
        var fresh = Array(ordered.filter { used.insert($0.id).inserted }.prefix(remaining))
        var resumed = false
        if let pending = study?.pending, calendar.isDate(pending.date,inSameDayAs:date),
           active[pending.item.id] == pending.item {
            if pending.item.fresh && remaining > 0 && waiting.isEmpty {
                fresh.removeAll { $0.id == pending.item.id }
                fresh.insert(pending.item,at:0)
                fresh = Array(fresh.prefix(remaining))
                resumed = true
            } else if let i = waiting.firstIndex(where:{ $0.id == pending.item.id }) {
                waiting.insert(waiting.remove(at:i),at:0)
                resumed = true
            }
        }
        return Agenda(due:waiting,fresh:fresh,today:today,weak:weak,practiced:exercises.count,
                      corrected:corrected,covered:covered,total:words.count,
                      canRecap:today.contains { active[$0.senseID] != nil },
                      canSpell:active.values.contains { $0.source != nil || previous[$0.id] != nil },
                      resumed:resumed,
                      spellingTerms:plan?.spelling == true ? Set(waiting.map { Reading.normalize($0.sense.term) }) : [])
    }
}
