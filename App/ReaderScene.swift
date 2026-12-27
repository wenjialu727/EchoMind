import SwiftUI
import EchoCore

enum Ink {
    // Text, controls and banners use separate roles. Keep the two background
    // modes explicit so that tint and its on-button text change together.
    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((rgb >> 16) & 255) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static let canvas = adaptive(0xF8F6F1, 0x101520)
    static let surface = adaptive(0xFFFFFF, 0x1D2433)
    static let bodyText = adaptive(0x19263E, 0xF6F4F1)
    static let secondaryText = adaptive(0x505C70, 0xC2CCDE)
    static let accent = adaptive(0x204886, 0xB7D1FF)
    static let actionText = adaptive(0xFFFFFF, 0x112342)
    static let attention = adaptive(0x993D1F, 0xFFB690)
    static let navy = Color(red: 0.086, green: 0.153, blue: 0.275)
    static let sand = Color(red: 1, green: 0.844, blue: 0.67)
    static let dusk = Color(red: 0.235, green: 0.337, blue: 0.529)
    static let ridge = Color(red: 0.36, green: 0.47, blue: 0.65)
    static let river = Color(red: 0.61, green: 0.73, blue: 0.89)
    static let sun = Color(red: 1, green: 0.62, blue: 0.40)
}

struct ReaderScene: View {
    let reading: Reading
    @EnvironmentObject private var session: StudySession
    @State private var selected: Reading.Line?
    @ScaledMetric(relativeTo: .body) private var typeSize = 21
    private var accent: Color { Ink.accent }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 19) {
                HStack(spacing: 9) {
                    Image(systemName: "book.pages.fill")
                        .foregroundStyle(accent).font(.title2)
                    Text("EchoMind").font(.system(.title2, design: .rounded, weight: .bold))
                    Spacer()
                    Label("本地样文", systemImage: "checkmark.circle")
                        .font(.caption.weight(.medium)).foregroundStyle(Ink.secondaryText)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("TRAVEL  /  01").tracking(2).font(.caption2.bold()).foregroundStyle(Ink.sand)
                    Text(reading.title).font(.title.bold())
                    Text("\(reading.terms.count) 个表达   ·   \(reading.lines.count) 个语境")
                        .font(.subheadline).foregroundStyle(.white)
                }
                .foregroundStyle(.white)
                .padding(22).padding(.trailing, 62)
                .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
                .background { Landscape().accessibilityHidden(true) }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("同词不同义").font(.title3.bold())
                    Text("轻点例句，比较同一个表达的两种意思。")
                        .font(.subheadline).foregroundStyle(Ink.secondaryText)
                }
                VStack(spacing: 0) {
                    ForEach(Array(reading.lines.enumerated()), id: \.element.id) { number, line in
                        if number > 0 { Divider().padding(.horizontal, 16) }
                        Button { selected = line } label: {
                            HStack(alignment: .top, spacing: 11) {
                                Text(String(format: "%02d", number + 1))
                                    .font(.caption.monospacedDigit().weight(.medium))
                                    .foregroundStyle(Ink.secondaryText).padding(.top, 6)
                                (Text(line.prefix) + Text(line.marked).bold().underline().foregroundColor(accent) + Text(line.suffix))
                                    .font(.system(size: typeSize, design: .serif))
                                    .lineSpacing(4).multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                if session.book.starterMark(line.id,in:reading) != nil {
                                    Image(systemName:"bookmark.fill").font(.footnote).foregroundStyle(accent).padding(.top,7)
                                } else {
                                    Image(systemName:"chevron.right").font(.caption.bold())
                                        .foregroundStyle(Ink.secondaryText).padding(.top,7)
                                }
                            }
                            .padding(.horizontal, 16).padding(.vertical, 17)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(line.anchor.snapshot)
                        .accessibilityHint("查看所选表达的含义")
                        .accessibilityIdentifier("line." + line.id)
                    }
                }
                .background(Ink.surface, in: RoundedRectangle(cornerRadius: 20))
            }
            .padding(.horizontal, 19).padding(.top, 14).padding(.bottom, 24)
        }
        .background(Ink.canvas.ignoresSafeArea())
        .safeAreaInset(edge:.bottom) {
            let total = reading.lines.filter { session.book.starterMark($0.id,in:reading) != nil }.count
            if total > 0 {
                Button { session.tab = .vocabulary } label: {
                    Label("已收藏 \(total) 处 · 查看生词本",systemImage:"bookmark.fill")
                }.buttonStyle(StudyButton()).padding(.horizontal,18).padding(.vertical,8)
                    .background(.bar).accessibilityIdentifier("sample.book")
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selected) { line in
            SenseSheet(line:line,reading:reading,accent:accent)
                .presentationDetents([.large]).presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
        }
    }
}

private struct SenseSheet: View {
    let line: Reading.Line
    let reading: Reading
    @EnvironmentObject private var session: StudySession
    @State private var error: String?
    let accent: Color
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(line.marked).font(.system(.largeTitle, design: .serif, weight: .bold))
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(Ink.secondaryText)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("关闭").accessibilityIdentifier("close.sense")
                }
                (Text(line.prefix) + Text(line.marked).foregroundColor(accent).bold() + Text(line.suffix))
                    .font(.system(.title3, design: .serif)).lineSpacing(3).foregroundStyle(Ink.bodyText).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 8) {
                    Text(line.sense.part + "  " + line.sense.meaning)
                        .font(.title3.bold()).foregroundStyle(accent)
                        .accessibilityIdentifier("meaning." + line.sense.id)
                    Text(line.sense.clue).font(.body).fixedSize(horizontal: false, vertical: true)
                }
                .padding(15).frame(maxWidth: .infinity, alignment: .leading)
                .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
                ForEach(reading.lookup(line.marked).filter { $0.id != line.sense.id }) { other in
                    HStack(alignment: .firstTextBaseline) {
                        Text("另一种用法").font(.subheadline).foregroundStyle(Ink.secondaryText)
                        Spacer()
                        Text(other.part + "  " + other.meaning).font(.body.weight(.medium))
                    }
                }
                Divider()
                Text("样文由人工标注。首次收藏时，原文一同存入「我的材料」。")
                    .font(.footnote).foregroundStyle(Ink.secondaryText)
            }
            .padding(.horizontal, 22).padding(.vertical, 26)
        }
        .safeAreaInset(edge:.bottom) {
            let saved = session.book.starterMark(line.id,in:reading)
            Button {
                do {
                    if saved == nil {
                        try session.change { try $0.collectExample(line.id,in:reading) }
                    }
                    dismiss()
                } catch { self.error = error.localizedDescription }
            } label: {
                if let saved { Label("已收藏「\(saved.sense.meaning)」· 返回",systemImage:"checkmark") }
                else { Label("收藏「\(line.sense.meaning)」",systemImage:"bookmark") }
            }.buttonStyle(StudyButton()).padding(.horizontal,20).padding(.vertical,10)
                .background(.bar).accessibilityIdentifier("sample.collect")
        }
        .problem($error)
    }
}

struct Landscape: View {
    var travel = true
    var body: some View {
        GeometryReader { geometry in
            let w = geometry.size.width
            let h = geometry.size.height
            let x = w - 46
            LinearGradient(colors: [Ink.navy, Ink.dusk],
                           startPoint: .leading, endPoint: .trailing)
            if travel {
                Circle().fill(Ink.sun)
                    .frame(width: 54, height: 54).position(x: x, y: h * 0.54)
            }
            Path { p in
                p.move(to: CGPoint(x: w * 0.43, y: h))
                p.addCurve(to: CGPoint(x: w, y: h * 0.4),
                           control1: CGPoint(x: w * 0.62, y: h * 0.54),
                           control2: CGPoint(x: w * 0.81, y: h * 0.78))
                p.addLine(to: CGPoint(x: w, y: h))
            }.fill(Ink.ridge)
            Path { p in
                p.move(to: CGPoint(x: w * 0.48, y: h))
                p.addQuadCurve(to: CGPoint(x: w, y: h * 0.75), control: CGPoint(x: w * 0.74, y: h * 0.52))
                p.addLine(to: CGPoint(x: w, y: h))
            }.fill(Ink.navy)
            Path { p in
                p.move(to: CGPoint(x: w * 0.62, y: h))
                p.addCurve(to: CGPoint(x: w * 0.92, y: h * 0.72),
                           control1: CGPoint(x: w * 0.94, y: h * 0.8),
                           control2: CGPoint(x: w * 0.65, y: h * 0.78))
                p.addCurve(to: CGPoint(x: w * 0.86, y: h),
                           control1: CGPoint(x: w * 0.64, y: h * 0.85),
                           control2: CGPoint(x: w, y: h * 0.8))
            }.fill(Ink.river)
            // Reserve the final 84 points for the artwork. All text rests
            // on the shaded field, even at large accessibility sizes.
            HStack(spacing: 0) {
                Ink.navy.opacity(0.69)
                LinearGradient(colors: [Ink.navy.opacity(0.69), .clear],
                               startPoint: .leading, endPoint: .trailing).frame(width: 72)
            }
            if travel {
                Image(systemName: "airplane").font(.title3).rotationEffect(.degrees(-26))
                    .foregroundStyle(.white).position(x: w * 0.91, y: h * 0.22)
            }
        }
        .background(Ink.navy)
    }
}
