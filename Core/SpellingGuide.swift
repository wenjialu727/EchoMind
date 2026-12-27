import Foundation

extension ExamCatalog {
    static func spellingKey(_ sense: Sense) -> String {
        sense.part + "\u{1f}" + sense.meaning
    }

    /// An ambiguous translation alone cannot specify which English card to recall.
    /// Only compare real book targets, never loosen the spelling evaluator.
    public func targetDescription(for sense: Sense) -> String? {
        guard let group = spellingGroups[Self.spellingKey(sense)],
              group.contains(sense.term) else { return nil }
        let n = sense.term.count
        if group.filter({ $0.count == n }).count == 1 {
            return "同义词辨别 · 本题 \(n) 个字符"
        }
        // Equal-length spellings need a non-letter cue. Keep the optional
        // first-letter hint separate so that using it still counts as help.
        switch sense.term {
        case "licence", "fibre", "analyse": return "本题采用英式拼写"
        case "license", "fiber", "analyze": return "本题采用美式拼写"
        case "anyway": return "后半部分表示道路或方式"
        case "anyhow": return "后半部分是表示怎样的疑问词"
        case "barrel": return "本题指常用于盛酒的圆桶"
        case "bucket": return "本题指常带提手的水桶"
        case "cargo": return "本题侧重运输中的货物"
        case "goods": return "本题侧重买卖的商品"
        case "consumer": return "本题侧重产品的最终使用者"
        case "customer": return "本题侧重向商家购买商品的顾客"
        case "ethnic": return "本题侧重族群和文化背景"
        case "racial": return "本题侧重种族分类"
        default: return "有多个相近词，本题 \(n) 个字符，可查看首字母提示"
        }
    }
}

extension Lesson {
    public func spellingGuide(in reading: Reading) -> String? {
        guard format == .spelling, spellingPrompt == nil else { return nil }
        return reading.catalog.targetDescription(for:item.sense)
    }
}
