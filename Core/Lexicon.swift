import Foundation

public struct LexicalEntry: Sendable {
    public let word: String
    public let phonetic: String
    public let glosses: [String]
    public let lemma: String
    public let tags: [String]
    public let usage: String?

    public static func splitGloss(_ gloss: String) -> (part: String, meaning: String) {
        let parts = gloss.split(separator:" ",maxSplits:1)
        let tagged = parts.count == 2 && parts[0].hasSuffix(".") && parts[0].count < 8
        return tagged ? (String(parts[0]),String(parts[1])) : ("释",gloss)
    }

    func senses(for key: String) -> [Sense] {
        glosses.enumerated().compactMap { i, gloss in
            let (part,meaning) = Self.splitGloss(gloss)
            guard !meaning.isEmpty else { return nil }
            return Sense(id:"dict.1.\(key).\(word).\(i)",term:key,
                         part:part,meaning:meaning,
                         clue:word == key ? "" : "原形 · " + word)
        }
    }
}

/// EM01: 4-byte magic, little-endian count, N+1 offsets, then UTF-8 records.
/// Read only the records along a binary search path. Never materialize the full index.
public struct Lexicon: Sendable {
    private let bytes: Data
    public let count: Int

    public init(url: URL) throws {
        let data = try Data(contentsOf:url,options:.mappedIfSafe)
        guard data.count >= 16, data.prefix(4).elementsEqual("EM01".utf8) else { throw ReadingError.invalidContent }
        bytes = data
        count = data.withUnsafeBytes { Int(UInt32(littleEndian:$0.loadUnaligned(fromByteOffset:4,as:UInt32.self))) }
        guard count > 0, 12 + count * 4 <= data.count, offset(0) == 12 + count * 4,
              offset(count) == data.count else { throw ReadingError.invalidContent }
    }

    private func offset(_ i: Int) -> Int {
        bytes.withUnsafeBytes {
            12 + count * 4 + Int(UInt32(littleEndian:$0.loadUnaligned(fromByteOffset:8 + i * 4,as:UInt32.self)))
        }
    }

    private func find(_ key: String) -> LexicalEntry? {
        var left = 0, right = count
        while left < right {
            let mid = (left + right) / 2
            let a = offset(mid), b = offset(mid+1)
            guard a < b, b <= bytes.count, b - a <= 65536 else { return nil }
            let line = bytes[a..<b]
            let word = line.prefix(while: { $0 != 9 })
            if word.elementsEqual(key.utf8) {
                let fields = String(decoding:line,as:UTF8.self).components(separatedBy:"\t")
                guard (5...6).contains(fields.count) else { return nil }
                return LexicalEntry(word:key,phonetic:fields[1],
                                    glosses:fields[2].split(separator:"\n").map(String.init),
                                    lemma:fields[3],tags:fields[4].split(separator:" ").map(String.init),
                                    usage:fields.count == 6 ? fields[5] : nil)
            }
            if word.lexicographicallyPrecedes(key.utf8) { left = mid+1 } else { right = mid }
        }
        return nil
    }

    public func entries(_ surface: String) -> [LexicalEntry] {
        let key = Reading.normalize(surface)
        guard !key.isEmpty, key.count <= 72 else { return [] }
        let exact = find(key)
        var base = exact?.lemma ?? ""
        if let space = key.firstIndex(of:" "), let first = find(String(key[..<space])), !first.lemma.isEmpty {
            base = first.lemma + String(key[space...])
        }
        var result = [LexicalEntry]()
        if !base.isEmpty, base != key, let root = find(base) { result.append(root) }
        if key == "leaves", let leaf = find("leaf") { result.append(leaf) }
        if let exact { result.append(exact) }
        return result
    }
}
