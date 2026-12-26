import Foundation

// Compiled with the production Core sources by local.py. No reimplementation of lookup.
struct Record: Encodable {
    let origin: String
    let term: String
    let senseID: String
    let textBefore: String
    let word: String
    let textAfter: String
    let annotation: String
    let clue: String
    let alternatives: [String]
}

struct Snapshot: Encodable {
    let title: String
    let revision: String
    let terms: [String]
    let items: [Record]
}

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let reading = try Reading(data: Data(contentsOf: url))
let entries = reading.lines.map { line in
    Record(origin: line.id, term: line.sense.term, senseID: line.sense.id,
           textBefore: line.prefix, word: line.marked, textAfter: line.suffix,
           annotation: "\(line.sense.part) \(line.sense.meaning)", clue: line.sense.clue,
           alternatives: reading.lookup(line.marked).filter { $0.id != line.sense.id }
            .map { "\($0.part) \($0.meaning)" })
}
let export = Snapshot(title: reading.title, revision: reading.lines[0].anchor.revision,
                      terms: reading.terms, items: entries)
let writer = JSONEncoder()
writer.outputFormatting = [.sortedKeys]
FileHandle.standardOutput.write(try writer.encode(export))
