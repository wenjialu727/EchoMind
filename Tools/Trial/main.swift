import Foundation

// Line protocol over stdin/stdout. This process has no network and no write access to the project.
struct Input: Decodable {
    let action: String
    let revision, title, text, choice, meaning: String?
    let line, first, last: Int?
    let remembered: Bool?
    let raw, kind, lessonID, selectionID: String?
    let plan: StudyPlan?
    let pages: [String]?
    let count: Int?
    let duration, start, end: Double?
}

struct Trial {
    let dictionary: Reading
    let path = URL(fileURLWithPath:"/tmp/local-learning.json")
    var file: NotebookFile
    var selection: (id: String, source: SourceAnchor)?
    var question: Lesson?
    var exercises: [StudyItem] = []
    var exerciseBatch: PracticeBatch?
    var exerciseKind: Drill?
    var exerciseDay: Date?
    var singleRetry = false
    var dayOffset = 0

    init() throws {
        dictionary = try Reading(data: Data(contentsOf:URL(fileURLWithPath:"Resources/Starter.json")),
                                 supplement:Data(contentsOf:URL(fileURLWithPath:"Resources/Learning.json")),
                                 lexicon:Lexicon(url:URL(fileURLWithPath:"Resources/English.elex")),
                                 exam:Data(contentsOf:URL(fileURLWithPath:"Resources/Exam.json")))
        file = try NotebookFile(url:path)
    }

    private func encode<T: Encodable>(_ value: T) throws -> Any {
        try JSONSerialization.jsonObject(with:JSONEncoder().encode(value),options:[.fragmentsAllowed])
    }

    private func fragments(_ span: SourceAnchor) throws -> [String] {
        let s = span.snapshot
        guard let range = span.resolve(revision:span.revision,sentence:span.sentence,text:s) else { throw StudyError.stale }
        return [String(s[..<range.lowerBound]),span.selected,String(s[range.upperBound...])]
    }

    mutating func handle(_ cmd: Input) throws -> [String:Any] {
        var response: [String:Any] = [:]
        let dict = dictionary
        var current = cmd.revision.flatMap { file.book.revision($0) }
        let today = Date()
        if cmd.action == "tomorrow" { dayOffset += 1; question = nil; exercises = []; exerciseBatch = nil }
        let now = Calendar.current.date(byAdding:.day,value:dayOffset,to:today) ?? today
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        switch cmd.action {
        case "starter","collectExample":
            if cmd.action == "collectExample", let id = cmd.choice {
                try file.update { try $0.collectExample(id,in:dict) }
                current = nil
            }
            response["starter"] = dict.lines.map { line -> [String:Any] in
                let mark = file.book.starterMark(line.id,in:dict)
                return ["id":line.id,"parts":[line.prefix,line.marked,line.suffix],
                        "meaning":line.sense.meaning,"clue":line.sense.clue,
                        "collected":mark?.sense.meaning ?? ""]
            }
        case "joinPages":
            let pages = try PDFPages(first:cmd.first ?? 0,last:cmd.last ?? 0,count:cmd.count ?? 0)
            return ["text":try pages.body(cmd.pages ?? [])]
        case "segment":
            guard let v = current, let audio = file.book.media?[v.document]?.track else { throw MediaError.invalid }
            var range: ListeningRange?
            if let start = cmd.start, let end = cmd.end {
                range = try ListeningRange(start:start,end:end,duration:audio.duration)
            }
            try file.update { try $0.setSegment(range,document:v.document) }
        case "decode":
            guard let bytes = Data(base64Encoded:cmd.raw ?? "") else { throw ImportError.encoding }
            return ["text":try TextImport.decode(bytes)]
        case "coverage":
            let terms = (cmd.text ?? "").components(separatedBy:"\n")
            return ["size":dict.lexicon?.count ?? 0,"missing":terms.filter { dict.lookup($0).isEmpty }]
        case "load","tomorrow": break
        case "configure":
            try file.update { try $0.configure(cmd.plan,using:dict.catalog) }
            question = nil
            exercises = []
            exerciseBatch = nil
        case "pause":
            guard let id = cmd.choice, let paused = cmd.remembered,
                  dict.catalog.contains(id,in:.combined) || file.book.cards.contains(where:{ $0.id == id }) else {
                throw PlanError.invalid
            }
            try file.update { $0.pause(id,paused:paused) }
            exercises = []
            exerciseBatch = nil
        case "browse":
            guard let name = cmd.kind, let chosen = ExamBook(rawValue:name) else { throw PlanError.invalid }
            let previous = file.book.historyBySense
            let filter = Reading.normalize(cmd.text ?? "")
            let all = dict.catalog.entries(chosen)
            let items = all.filter { filter.isEmpty || $0.term.contains(filter) || $0.meaning.contains(filter) }
            let skip = min(max(0,cmd.first ?? 0),items.count)
            let page: [[String:Any]] = items.dropFirst(skip).prefix(30).map { sense in
                ["id":sense.id,"term":sense.term,"part":sense.part,"meaning":sense.meaning,
                 "learned":previous[sense.id] != nil,"paused":file.book.study?.paused.contains(sense.id) == true]
            }
            return ["matches":items.count,"entries":page,"start":skip,"count":all.count,
                    "covered":all.filter { previous[$0.id] != nil }.count]
        case "reopen":
            file = try NotebookFile(url:path)
            question = nil
            exercises = []
            exerciseBatch = nil
            selection = nil
        case "create","edit":
            if cmd.action == "edit" && current == nil { throw StudyError.stale }
            current = try file.update { book in
                if cmd.action == "create", let raw = cmd.raw, let kind = cmd.kind.flatMap(ImportKind.init(rawValue:)) {
                    var media: MaterialMedia?
                    if kind == .audio { media = .audio(try AudioTrack(duration:cmd.duration ?? 0,suffix:"wav")) }
                    if kind == .pdf {
                        media = .pdf(try PDFPages(first:cmd.first ?? 0,last:cmd.last ?? 0,count:cmd.count ?? 0))
                    }
                    let corrected = cmd.text ?? ""
                    return try book.imported(title:cmd.title ?? "",raw:raw.isEmpty ? corrected : raw,
                                             corrected:corrected,kind:kind,media:media)
                }
                return try book.save(title:cmd.title ?? "", body:cmd.text ?? "", editing:cmd.action == "edit" ? current : nil)
            }
            selection = nil
        case "select":
            guard let v = current, let line = cmd.line, let first = cmd.first else { throw StudyError.stale }
            let lines = v.sentences
            guard lines.indices.contains(line) else { throw StudyError.stale }
            let anchor = try lines[line].select(in:v.id,from:first,to:cmd.last ?? first)
            // Browser tabs share this worker. A revision may contain the same word twice.
            let token = UUID().uuidString
            selection = (token, anchor)
            response["selectionID"] = token
            response["focus"] = try fragments(anchor)
            response["context"] = try encode(ContextRequest(anchor))
            response["entries"] = dict.lexicon?.entries(anchor.selected).map {
                ["word":$0.word,"sound":$0.phonetic,"lines":$0.glosses,
                 "meanings":$0.glosses.map { LexicalEntry.splitGloss($0).meaning },
                 "usage":$0.usage ?? ""] as [String:Any]
            } ?? []
            response["options"] = try encode(file.book.candidates(anchor.selected,using:dict))
        case "save":
            guard let active = selection, active.id == cmd.selectionID,
                  active.source.revision == current?.id else { throw StudyError.stale }
            let span = active.source
            try file.update {
                if let id = cmd.choice { try $0.confirm(id,at:span,using:dict) }
                else { try $0.define(cmd.meaning ?? "",at:span,using:dict) }
            }
            selection = nil
        case "review":
            exercises = []
            exerciseBatch = nil
            singleRetry = false
            question = try file.update { try $0.begin(using:dict,on:now) }
        case "practice":
            guard let kind = cmd.kind.flatMap(Drill.init(rawValue:)) else { throw PlanError.empty }
            if let id = cmd.choice {
                let items = file.book.practiceItems(kind,using:dict,on:now)
                guard let target = items.first(where:{ $0.id == id }),
                      file.book.historyBySense[id]?.weak == true else { throw PlanError.changed }
                exerciseBatch = nil
                exercises = [target]
            } else {
                let batch = file.book.practiceBatch(kind,using:dict,on:now,page:cmd.first ?? 0)
                guard !batch.items.isEmpty else { throw PlanError.empty }
                exercises = batch.items
                exerciseBatch = batch
            }
            exerciseKind = kind
            exerciseDay = now
            singleRetry = cmd.choice != nil
            guard !exercises.isEmpty else { throw PlanError.empty }
            let head = exercises[0]
            question = try file.update { $0.practice(head,kind:kind,using:dict,on:now) }
            exercises.removeFirst()
        case "practiceNext":
            guard let kind = cmd.kind.flatMap(Drill.init(rawValue:)), kind == exerciseKind,
                  question == nil, let started = exerciseDay,
                  Calendar.current.isDate(started,inSameDayAs:now), !exercises.isEmpty
            else { throw PlanError.changed }
            let head = exercises[0]
            question = try file.update { $0.practice(head,kind:kind,using:dict,on:now) }
            exercises.removeFirst()
        case "reveal":
            guard let item = question else { throw StudyError.stale }
            if let id = cmd.lessonID, id != item.id { throw PlanError.changed }
            question = try file.update { try $0.help(item,on:now) }
        case "answer":
            guard let item = question else { throw StudyError.recorded }
            if let id = cmd.lessonID, id != item.id { throw PlanError.changed }
            let answer: Response
            if cmd.kind == "giveUp" { answer = .giveUp }
            else if let rating = cmd.kind.flatMap(Rating.init(rawValue:)) { answer = .rating(rating) }
            else if let typed = cmd.text { answer = .spelling(typed) }
            else if let success = cmd.remembered { answer = .recall(success) }
            else { answer = .choice(cmd.choice ?? "") }
            let result = try file.update { try $0.finish(answer,lesson:item,on:now) }
            question = nil
            response["result"] = try encode(result)
            response["returnToPlan"] = singleRetry
            if let origin = item.item.source, let saved = file.book.revision(origin.revision), saved.resolves(origin) {
                response["reviewOrigin"] = ["title":saved.title,"number":saved.number,"document":saved.document,
                                              "lines":saved.sentences.map(\.text),"line":origin.sentence,
                                              "parts":try fragments(origin)] as [String:Any]
            }
            response["correct"] = item.item.sense.meaning
            response["term"] = item.item.sense.term
            response["status"] = result.attempt?.title ?? (result.gaveUp == true ? "未掌握" : result.success ? "加练通过" : "再巩固一下")
            response["again"] = exercises.isEmpty ? "" : (item.drill?.rawValue ?? "")
            if item.drill != nil, exercises.isEmpty, let batch = exerciseBatch, batch.hasNext {
                response["nextBatch"] = batch.page + 1
            }
            if let first = result.attempt { response["next"] = formatter.string(from:first.next) }
        default: throw StudyError.stale
        }
        if ["review","reveal","practice","practiceNext"].contains(cmd.action), let q = question {
            response["lesson"] = try encode(q)
            if q.format == .spelling { response["spellingMeaning"] = q.spellingMeaning }
            response["seen"] = q.answerSeen
            if q.drill != nil, let batch = exerciseBatch, batch.pageCount > 1 {
                response["batch"] = batch.rangeLabel
            }
            if let prompt = q.spellingPrompt { response["spellingPrompt"] = prompt }
            else if let guide = q.spellingGuide(in:dict) { response["spellingGuide"] = guide }
            response["options"] = try encode(q.options)
            response["label"] = q.item.label
            response["example"] = q.example(in:dict) ?? ""
            response["sound"] = dict.lexicon?.entries(q.item.sense.term).first?.phonetic ?? ""
            if let span = q.item.source {
                response["focus"] = try fragments(span)
                response["originDocument"] = file.book.revision(span.revision)?.document
            }
            if q.revealed { response["correct"] = q.item.sense.meaning }
            if q.hinted { response["hint"] = q.hint }
        }
        let book = file.book
        response["media"] = try encode(book.media ?? [:])
        let v = current ?? book.latest.first
        if let v {
            response["revision"] = try encode(v)
            response["versions"] = book.history(v.document).map { ["id":$0.id, "number":String($0.number)] }
            response["latest"] = v.id == book.history(v.document).first?.id
            response["lines"] = v.sentences.map { line -> [String:Any] in
                let marks = book.marks.map(\.source).filter { $0.revision == v.id && $0.sentence == String(line.id) }
                let words = line.words.map { w -> [String:Any] in
                    let tagged = marks.contains { $0.start <= w.range.location && $0.start + $0.count >= NSMaxRange(w.range) }
                    return ["word":w.word, "before":w.prefix, "after":w.suffix, "tagged":tagged]
                }
                return ["text":line.text,"words":words]
            }
        }
        response["documents"] = book.latest.map { ["title":$0.title, "id":$0.id, "document":$0.document] }
        response["cards"] = try book.cards.map { card -> [String:Any] in
            let origins = try card.sources.map { span -> [String:Any] in
                ["revision":span.revision, "line":span.sentence,
                 "number":book.revision(span.revision)?.number ?? 0, "parts":try fragments(span)]
            }
            return ["term":card.sense.term,"meaning":card.sense.meaning,"sources":origins,
                    "id":card.id,"paused":book.study?.paused.contains(card.id) == true]
        }
        let schedule = book.agenda(using:dict.catalog,on:now)
        let records: [[String:Any]] = schedule.today.reversed().map { row in
            let term = row.detail?.sense.term ?? row.source?.selected ?? ""
            let hidden = schedule.hidesForSpelling(term)
            return ["term":hidden ? "拼写练习" : term,"result":row.title,
                    "meaning":hidden ? "待测词已隐藏" : (row.detail?.sense.meaning ?? ""),
                    "new":row.isNew,"next":formatter.string(from:row.next)]
        }
        if ["configure","tomorrow","load","reopen"].contains(cmd.action) {
            var pages = [String:[String]]()
            for kind in Drill.allCases {
                let first = book.practiceBatch(kind,using:dict,on:now)
                if first.pageCount > 1 {
                    pages[kind.rawValue] = (0..<first.pageCount).map { first.rangeLabel(for:$0) }
                }
            }
            response["batches"] = pages
        }
        response["agenda"] = ["due":schedule.due.count,"fresh":schedule.fresh.count,"learned":schedule.learned,
                              "reviewed":schedule.reviewed,"covered":schedule.covered,"total":schedule.total,
                              "weak":schedule.weak.count,"practiced":schedule.practiced,"corrected":schedule.corrected,
                              "resumed":schedule.resumed,"today":records,"date":formatter.string(from:now),
                              "canSpell":schedule.canSpell,"canRecap":schedule.canRecap,
                              "simulated":dayOffset,"next":schedule.nextPreview ?? ""] as [String:Any]
        response["titles"] = Dictionary(uniqueKeysWithValues:ExamBook.allCases.map {
            ($0.rawValue,$0.title + " · " + String(dict.catalog.count($0)) + " 词")
        })
        if let plan = book.plan { response["plan"] = try encode(plan) }
        response["due"] = schedule.queue.count
        response["answers"] = book.attempts.count
        return response
    }
}

var trial = try Trial()
while let input = readLine() {
    do {
        let command = try JSONDecoder().decode(Input.self,from:Data(input.utf8))
        let result = try trial.handle(command)
        FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject:result))
    } catch {
        FileHandle.standardOutput.write(try JSONEncoder().encode(["error":error.localizedDescription]))
    }
    FileHandle.standardOutput.write(Data([10]))
}
