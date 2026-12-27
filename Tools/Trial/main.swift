import Foundation

// Line protocol over stdin/stdout. This process has no network and no write access to the project.
struct Input: Decodable {
    let action: String
    let revision, title, text, choice, meaning: String?
    let line, first, last: Int?
    let remembered: Bool?
    let raw, kind: String?
}

struct Trial {
    let dictionary: Reading
    let path = URL(fileURLWithPath:"/tmp/local-learning.json")
    var file: NotebookFile
    var source: SourceAnchor?
    var question: Question?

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
        let now = Date()
        switch cmd.action {
        case "decode":
            guard let bytes = Data(base64Encoded:cmd.raw ?? "") else { throw ImportError.encoding }
            return ["text":try TextImport.decode(bytes)]
        case "coverage":
            let terms = (cmd.text ?? "").components(separatedBy:"\n")
            return ["size":dict.lexicon?.count ?? 0,"missing":terms.filter { dict.lookup($0).isEmpty }]
        case "load": break
        case "reopen":
            file = try NotebookFile(url:path)
            question = nil
            source = nil
        case "create","edit":
            if cmd.action == "edit" && current == nil { throw StudyError.stale }
            current = try file.update { book in
                if cmd.action == "create", let raw = cmd.raw, let kind = cmd.kind.flatMap(ImportKind.init(rawValue:)) {
                    return try book.imported(title:cmd.title ?? "",raw:raw,corrected:cmd.text ?? "",kind:kind)
                }
                return try book.save(title:cmd.title ?? "", body:cmd.text ?? "", editing:cmd.action == "edit" ? current : nil)
            }
            source = nil
        case "select":
            guard let v = current, let line = cmd.line, let first = cmd.first else { throw StudyError.stale }
            let lines = v.sentences
            guard lines.indices.contains(line) else { throw StudyError.stale }
            let anchor = try lines[line].select(in:v.id,from:first,to:cmd.last ?? first)
            source = anchor
            response["focus"] = try fragments(anchor)
            response["context"] = try encode(ContextRequest(anchor))
            response["entries"] = dict.lexicon?.entries(anchor.selected).map {
                ["word":$0.word,"sound":$0.phonetic,"lines":$0.glosses,"usage":$0.usage ?? ""] as [String:Any]
            } ?? []
            response["options"] = try encode(file.book.candidates(anchor.selected,using:dict))
        case "save":
            guard let span = source, span.revision == current?.id else { throw StudyError.stale }
            try file.update {
                if let id = cmd.choice { try $0.confirm(id,at:span,using:dict) }
                else { try $0.define(cmd.meaning ?? "",at:span,using:dict) }
            }
            source = nil
        case "review":
            guard let card = file.book.due(on:now).first else { throw StudyError.recorded }
            let item = try file.book.question(for:card.id,using:dict,on:now)
            question = item
            response["focus"] = try fragments(item.mark.source)
            response["options"] = try encode(item.choices)
        case "answer":
            guard let item = question else { throw StudyError.recorded }
            let answer: Answer = cmd.remembered.map { .recall($0) } ?? .choice(cmd.choice ?? "")
            let result = try file.update { try $0.submit(answer,for:item,on:now) }
            question = nil
            response["result"] = try encode(result)
            response["correct"] = item.mark.sense.meaning
        case "reveal":
            guard let item = question, item.recall else { throw StudyError.stale }
            response["correct"] = item.mark.sense.meaning
        default: throw StudyError.stale
        }
        let book = file.book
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
            return ["term":card.sense.term,"meaning":card.sense.meaning,"sources":origins]
        }
        response["due"] = book.due(on:now).count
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
