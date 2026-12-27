import Foundation

public enum MediaError: String, LocalizedError, Equatable {
    case invalid = "材料信息与文件不匹配，请重新导入。"
    case tooLarge = "文件过大。请选择 20 MB 以内的 PDF 或音频。"
    case locked = "这份 PDF 无法打开。请使用可复制文字的未加密 PDF。"
    case pages = "每次最多导入连续 12 页，起止页必须在文档范围内。"
    case scan = "有页面没有可读文字。请缩小页码范围，或将扫描页作为图片识别。"
    case duration = "请选取 1 秒至 3 分钟的英语片段。"
    case audio = "无法读取音频，请换用可播放的 M4A、MP3、WAV 或 AIFF。"
    case clip = "片段终点需比起点至少晚 0.5 秒。"
    case silence = "没有检测到清晰声音。可以重新录制或手动补文。"
    case speech = "未能生成可靠的英文初稿，仍可试听、重试或手动补文。"
    case unavailable = "未找到本地英文转写模型。可先试听并手动补文。"
    public var errorDescription: String? { rawValue }
}

public struct PDFPages: Codable, Equatable, Sendable {
    public let first, last, count: Int
    public init(first: Int, last: Int, count: Int) throws {
        self.first = first; self.last = last; self.count = count
        guard valid else { throw MediaError.pages }
    }
    var valid: Bool { first >= 1 && first <= last && last <= count && last - first < 12 }
    public var title: String { first == last ? "PDF · 第 \(first) 页" : "PDF · 第 \(first)–\(last) 页" }

    public func body(_ pages: [String]) throws -> String {
        guard valid && pages.count == last - first + 1 else { throw MediaError.pages }
        let trimmed = pages.map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }
        guard trimmed.allSatisfy({ !$0.isEmpty }) else { throw MediaError.scan }
        return try TextImport.validate(trimmed.joined(separator:"\n\n"))
    }
}

public struct ListeningRange: Codable, Equatable, Sendable {
    public let start, end: Double
    public init(start: Double, end: Double, duration: Double) throws {
        self.start = start; self.end = end
        guard valid(duration) else { throw MediaError.clip }
    }
    public func valid(_ duration: Double) -> Bool {
        // Decimal timestamps can round in opposite directions (0.7 - 0.2).
        // Allow one representable step at the boundary, not a whole display tick.
        duration.isFinite && start.isFinite && end.isFinite &&
        start >= 0 && end <= duration && end > start && end >= (start + 0.5).nextDown
    }
    public func restartIfNeeded(_ time: Double) -> Double { time < start || time >= end ? start : time }
}

public struct AudioTrack: Codable, Equatable, Sendable {
    public static let formats = ["m4a","mp3","wav","aiff","aif"]
    public static let limit = 180.0
    public let duration: Double
    public let suffix: String
    public let recorded: Bool
    public private(set) var segment: ListeningRange?
    public init(duration: Double, suffix: String, recorded: Bool = false) throws {
        guard duration.isFinite, (1...Self.limit).contains(duration) else { throw MediaError.duration }
        guard Self.formats.contains(suffix.lowercased()) else { throw MediaError.audio }
        self.duration = duration
        self.suffix = suffix.lowercased()
        self.recorded = recorded
    }
    public mutating func setSegment(_ value: ListeningRange?) throws {
        guard value?.valid(duration) != false else { throw MediaError.clip }
        segment = value
    }
    var valid: Bool {
        Self.formats.contains(suffix) && (1...Self.limit).contains(duration) && segment?.valid(duration) != false
    }
}

public enum MaterialMedia: Codable, Equatable, Sendable {
    case audio(AudioTrack)
    case pdf(PDFPages)

    public var track: AudioTrack? { if case .audio(let value) = self { return value }; return nil }
    public func valid(for kind: ImportKind) -> Bool {
        switch (kind,self) {
        case (.audio,.audio(let audio)): return audio.valid
        case (.pdf,.pdf(let pages)): return pages.valid
        default: return false
        }
    }
}

extension Notebook {
    public mutating func setSegment(_ range: ListeningRange?, document: String) throws {
        guard var track = media?[document]?.track else { throw MediaError.invalid }
        try track.setSegment(range)
        media?[document] = .audio(track)
    }
}
