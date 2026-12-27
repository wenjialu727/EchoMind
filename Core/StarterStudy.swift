import Foundation

// Each bundled edition gets one stable document. Its preview always refers to
// the original example, even after the learner edits their copy of the article.
extension Notebook {
    private func starterRevision(in reading: Reading) -> Revision? {
        guard let edition = reading.lines.first?.anchor.revision else { return nil }
        return versions.first { $0.document == "starter." + edition && $0.number == 1 }
    }

    private func starterSource(_ id: String, in reading: Reading) -> SourceAnchor? {
        guard let v = starterRevision(in:reading),
              let index = reading.lines.firstIndex(where:{ $0.id == id }) else { return nil }
        let example = reading.lines[index].anchor
        let source = SourceAnchor(revision:v.id, sentence:String(index), text:example.snapshot,
                                  span:NSRange(location:example.start,length:example.count))
        guard v.resolves(source) else { return nil }
        return source
    }

    public func starterMark(_ id: String, in reading: Reading) -> Mark? {
        starterSource(id,in:reading).flatMap { at($0) }
    }

    public mutating func collectExample(_ id: String, in reading: Reading) throws {
        guard let line = reading.lines.first(where:{ $0.id == id }) else { throw StudyError.stale }
        var candidate = self
        if candidate.starterRevision(in:reading) == nil {
            try candidate.save(title:reading.title,body:reading.lines.map(\.anchor.snapshot).joined(separator:"\n"),
                               document:"starter." + line.anchor.revision)
        }
        guard let source = candidate.starterSource(id,in:reading) else { throw StudyError.stale }
        // A previous personal correction is more authoritative than the sample.
        guard candidate.at(source) == nil else { return }
        try candidate.confirm(line.sense.id,at:source,using:reading)
        self = candidate
    }
}
