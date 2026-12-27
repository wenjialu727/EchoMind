import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum EnglishError: String, LocalizedError {
    case missing = "暂无对应英文释义。可以继续使用本地词典。"
    case offline = "暂时查不到在线英义，本地词典仍可用。"
    public var errorDescription: String? { rawValue }
}

public struct EnglishReference: Equatable, Sendable {
    public let word: String
    public let glosses: [String]
    public let attribution: String?
    public let license: URL?
    public let source: URL?

    public static func endpoint(_ value: String) -> URL? {
        let term = Reading.normalize(value)
        guard term.range(of:#"^[a-z][a-z'-]{0,55}$"#,options:.regularExpression) != nil else { return nil }
        return URL(string:"https://api.dictionaryapi.dev/api/v2/entries/en/"+term)
    }

    public static func parse(_ data: Data, term: String) throws -> Self {
        struct Entry: Decodable {
            struct Group: Decodable {
                struct Definition: Decodable { let definition: String }
                let partOfSpeech: String
                let definitions: [Definition]
            }
            struct License: Decodable { let name, url: String }
            let word: String
            let meanings: [Group]
            let license: License?
            let sourceUrls: [String]?
        }
        func link(_ address: String?, host: String) -> URL? {
            guard let text = address, let url = URL(string:text), url.host == host,
                  url.scheme == "https", url.user == nil, url.password == nil else { return nil }
            return url
        }
        guard data.count <= 1_048_576, let entries = try? JSONDecoder().decode([Entry].self,from:data),
              let entry = entries.first(where:{ Reading.normalize($0.word) == Reading.normalize(term) })
        else { throw EnglishError.missing }
        let glosses = entry.meanings.compactMap { group -> String? in
            guard let first = group.definitions.first?.definition, !first.isEmpty else { return nil }
            return group.partOfSpeech + " · " + first
        }
        guard !glosses.isEmpty else { throw EnglishError.missing }
        return Self(word:entry.word,glosses:Array(glosses.prefix(4)),attribution:entry.license?.name,
                    license:link(entry.license?.url,host:"creativecommons.org"),
                    source:link(entry.sourceUrls?.first,host:"en.wiktionary.org"))
    }

    public static func fetch(_ term: String) async throws -> Self {
        guard let url = endpoint(term) else { throw EnglishError.missing }
        let session = URLSession(configuration:.ephemeral)
        defer { session.invalidateAndCancel() }
        let (data,response) = try await session.data(for:URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,
                                                                 timeoutInterval:12))
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            if (response as? HTTPURLResponse)?.statusCode == 404 { throw EnglishError.missing }
            throw EnglishError.offline
        }
        return try parse(data,term:term)
    }
}
