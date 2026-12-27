import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct ContextRequest: Codable, Equatable, Sendable {
    public let mode: String
    public let sentence: String
    public let term: String?
    public let start: Int?

    public init(sentence: String) {
        mode = "translate"
        self.sentence = sentence
        term = nil
        start = nil
    }

    public init(_ source: SourceAnchor) {
        mode = "sense"
        sentence = source.snapshot
        term = source.selected
        start = source.start
    }
}

public enum ContextFailure: String, LocalizedError {
    case invalidURL = "请使用 HTTPS 服务地址，或本机回环地址。"
    case tooLong = "单句最多 500 字，选词最多 72 字。请缩短后再试。"
    case invalidResponse = "没有得到可靠的结果，请手动判断或稍后重试。"
    case unavailable = "暂时连不上语言服务。可检查服务地址，或继续离线阅读和手选释义。"
    public var errorDescription: String? { rawValue }
}

public struct ContextReply: Decodable, Sendable {
    public let model: String
    public let status: String
    public let gloss: String?
    public let reason: String?
    public let choice: String?
    public let translation: String?

    /// Compare complete glosses or explicitly listed alternatives, never arbitrary substrings.
    /// Unknown paraphrases are still editable. A personal entry is never a provider choice.
    public static func checked(_ data: Data, for request: ContextRequest, options: [Sense]) throws -> Self {
        let shared = options.filter { !$0.id.hasPrefix("personal.") }
        let reply = try checked(data,for:request,allowed:Set(shared.map(\.id)))
        guard let gloss = reply.gloss else { return reply }
        func key(_ text: String) -> String {
            text.filter { !$0.isWhitespace && !"….,，、;；。!！?？“”‘’\"'「」『』".contains($0) }
        }
        let target = key(gloss)
        func matches(_ option: Sense) -> Bool {
            key(option.meaning) == target ||
            option.meaning.split(whereSeparator:{ ",，;；、".contains($0) }).contains { key(String($0)) == target }
        }
        let conflict: Bool
        if let id = reply.choice, let chosen = shared.first(where:{ $0.id == id }) {
            conflict = !matches(chosen) && shared.contains(where:matches)
        } else {
            // Different bridge versions rank truncated lists differently. Without the exact
            // window, a suggestion equal to an omitted entry must remain editable.
            let eligible = shared.filter { $0.meaning.unicodeScalars.count <= 85 }
            conflict = eligible.count <= 6 && eligible.contains { key($0.meaning) == target }
        }
        guard conflict else { return reply }
        return Self(model:reply.model,status:"uncertain",gloss:nil,
                    reason:"本句释义与候选选择矛盾，请对照原句手选或自填。",choice:nil,translation:nil)
    }

    /// Wire-format and ID validation. Interactive callers also supply meanings above.
    public static func checked(_ data: Data, for request: ContextRequest, allowed: Set<String>) throws -> Self {
        guard data.count <= 12288, let reply = try? JSONDecoder().decode(Self.self,from:data),
              !reply.model.isEmpty, reply.model.count < 60 else { throw ContextFailure.invalidResponse }
        func valid(_ text: String?, _ max: Int) -> Bool {
            guard let text else { return false }
            return text.count <= max && text.range(of:#"\p{Han}"#,options:.regularExpression) != nil
        }
        switch (request.mode, reply.status) {
        case ("translate","translated"):
            guard reply.choice == nil, valid(reply.translation,600), reply.gloss == nil else { throw ContextFailure.invalidResponse }
        case ("sense","uncertain"):
            guard reply.choice == nil, reply.gloss == nil, reply.translation == nil,
                  valid(reply.reason,180) else { throw ContextFailure.invalidResponse }
        case ("sense","matched"), ("sense","suggested"):
            guard valid(reply.reason,180), valid(reply.gloss,100), valid(reply.translation,600),
                  reply.status == "matched" ? allowed.contains(reply.choice ?? "") : reply.choice == nil
            else { throw ContextFailure.invalidResponse }
        default: throw ContextFailure.invalidResponse
        }
        return reply
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

public enum ContextClient {
    public static let local = "http://127.0.0.1:8765"

    public static func endpoint(_ address: String) throws -> URL {
        guard let parts = URLComponents(string:address), let host = parts.host, !host.isEmpty,
              parts.query == nil, parts.fragment == nil, parts.user == nil, parts.password == nil,
              parts.path == "" || parts.path == "/",
              parts.scheme == "https" || (parts.scheme == "http" && ["localhost","127.0.0.1"].contains(host)),
              let url = parts.url else { throw ContextFailure.invalidURL }
        return url.appendingPathComponent("v1/context")
    }

    public static func fetch(_ request: ContextRequest, address: String, options: [Sense]) async throws -> ContextReply {
        guard request.sentence.utf16.count <= 500, (request.term?.utf16.count ?? 0) <= 72 else {
            throw ContextFailure.tooLong
        }
        let url = try endpoint(address)
        let onHost = ["127.0.0.1","localhost"].contains(url.host ?? "")
        var outgoing = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:onHost ? 115 : 45)
        outgoing.httpMethod = "POST"
        outgoing.httpBody = try JSONEncoder().encode(request)
        outgoing.setValue("application/json",forHTTPHeaderField:"Content-Type")
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = onHost ? 118 : 48
        let session = URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        do {
            try Task.checkCancellation()
            let (data,response) = try await session.data(for:outgoing)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw ContextFailure.unavailable }
            return try ContextReply.checked(data,for:request,options:options)
        } catch let failure as ContextFailure { throw failure }
        catch { throw ContextFailure.unavailable }
    }
}
