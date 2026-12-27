import Foundation

public enum ImportError: String, LocalizedError, Equatable {
    case encoding = "无法读取这份 TXT。请使用 UTF-8 或带 BOM 的 UTF-16 纯文本。"
    case size = "文件过大。TXT 上限 256 KB，单张图片上限 20 MB。"
    case noImage = "无法解码这张图片，请换用清晰的 JPEG、HEIC 或 PNG。"
    case noText = "没有识别到英文。请调整方向、裁切范围或换一张清晰的图片。"
    public var errorDescription: String? { rawValue }
}

public enum TextImport {
    public static let limit = 256 * 1024
    public static let imageLimit = 20 * 1024 * 1024

    public static func decode(_ data: Data) throws -> String {
        guard data.count <= limit else { throw ImportError.size }
        let text: String?
        if data.starts(with:[0xff,0xfe]) || data.starts(with:[0xfe,0xff]) {
            guard data.count % 2 == 0 else { throw ImportError.encoding }
            text = String(data:data.dropFirst(2),encoding:data.first == 0xff ? .utf16LittleEndian : .utf16BigEndian)
        } else {
            let bom = data.starts(with:[0xef,0xbb,0xbf]) ? 3 : 0
            text = String(data:data.dropFirst(bom),encoding:.utf8)
        }
        guard let text, !text.unicodeScalars.contains(where: {
            CharacterSet.controlCharacters.contains($0) && !CharacterSet.whitespacesAndNewlines.contains($0)
        }) else { throw ImportError.encoding }
        return try validate(text)
    }

    public static func validate(_ text: String) throws -> String {
        guard text.count <= 20_000 else { throw StudyError.tooLong }
        guard text.range(of:#"\p{Latin}"#,options:.regularExpression) != nil else { throw StudyError.empty }
        return text
    }
}

public enum ImportKind: String, Codable, Sendable { case image, txt, pdf, audio }

extension Notebook {
    @discardableResult
    public mutating func imported(title: String, raw: String, corrected: String, kind: ImportKind,
                                  document: String = UUID().uuidString, media: MaterialMedia? = nil) throws -> Revision {
        var next = self
        if kind == .pdf || kind == .audio {
            guard let media, media.valid(for:kind) else { throw MediaError.invalid }
            if next.media == nil { next.media = [:] }
            next.media?[document] = media
        } else if media != nil { throw MediaError.invalid }
        let first = try next.save(title:title,body:raw,origin:kind,document:document)
        let result = raw.utf8.elementsEqual(corrected.utf8) ? first :
            try next.save(title:title,body:corrected,editing:first)
        self = next
        return result
    }
}
