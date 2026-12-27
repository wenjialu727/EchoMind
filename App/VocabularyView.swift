import SwiftUI
import EchoCore

struct VocabularyView: View {
    @EnvironmentObject private var session: StudySession
    @State private var showOriginal: ChosenSpan?
    @State private var correcting: ChosenSpan?
    @State private var query = ""
    @State private var error: String?

    var body: some View {
        let cards = session.book.cards
        NavigationStack {
            ScrollView {
                LazyVStack(alignment:.leading,spacing:15) {
                    if cards.isEmpty {
                        ContentUnavailableView("还没有收藏",systemImage:"bookmark",
                                               description:Text("在「阅读」里新建材料，点选单词或短语，再确认它在原句中的意思。"))
                            .padding(.top,50)
                    } else {
                        Text("\(cards.count) 个词义   ·   \(session.book.marks.count) 处原文")
                            .font(.subheadline).foregroundStyle(.secondary)
                        if cards.count > 3 {
                            TextField("查找表达或释义",text:$query).textFieldStyle(.roundedBorder)
                        }
                        ForEach(cards.filter { query.isEmpty || $0.sense.term.localizedCaseInsensitiveContains(query)
                            || $0.sense.meaning.localizedCaseInsensitiveContains(query) }) { card in
                            entry(card)
                        }
                    }
                }.padding(18)
            }.background(Color(uiColor:.systemGroupedBackground))
                .navigationTitle("生词本")
                .problem($error)
                .sheet(item:$correcting) { choice in
                    MeaningPicker(source:choice.source) { _ in }
                }
                .sheet(item:$showOriginal) { choice in
                    if let v = session.book.revision(choice.source.revision) {
                        OriginalView(revision:v,focus:choice.source)
                    }
                }
        }
    }

    private func entry(_ card: Card) -> some View {
        let paused = session.book.study?.paused.contains(card.id) == true
        return VStack(alignment:.leading,spacing:12) {
            HStack(alignment:.firstTextBaseline) {
                Text(card.sense.term).font(.system(.title2,design:.serif,weight:.bold))
                Spacer()
                Text("\(card.sources.count) 处").font(.caption.bold()).foregroundStyle(.secondary)
                Button {
                    do { try session.change { $0.pause(card.id,paused:!paused) } }
                    catch { self.error = error.localizedDescription }
                } label: {
                    Image(systemName:paused ? "play.circle.fill" : "pause.circle")
                        .font(.title3).frame(width:42,height:42)
                }.accessibilityLabel(paused ? "恢复此义项" : "暂停此义项")
                    .accessibilityIdentifier("pause." + card.id)
            }
            if paused { Text("已暂停复习 · 点播放按钮恢复").font(.caption).foregroundStyle(.secondary) }
            DictionaryNote(term:card.sense.term)
            Text(card.sense.part + "  " + card.sense.meaning).font(.headline).foregroundStyle(.tint)
            WordDetails(term:card.sense.term,senses:session.dictionary.lookup(card.sense.term))
            ForEach(Array(card.sources.enumerated()),id:\.element) { index, source in
                if let v = session.book.revision(source.revision) {
                    Divider()
                    Highlight(source:source)
                    Text("\(v.title)  ·  V\(v.number)").font(.caption).lineLimit(1).foregroundStyle(.secondary)
                    HStack {
                        Button { showOriginal = ChosenSpan(source:source) } label: {
                            Label("回看原文",systemImage:"arrow.uturn.backward").font(.subheadline.bold()).frame(minHeight:38)
                        }.accessibilityIdentifier("origin.\(card.id).\(index)")
                        Spacer()
                        Button("改选词义") { correcting = ChosenSpan(source:source) }
                            .font(.subheadline).frame(minHeight:38)
                            .accessibilityIdentifier("correct.\(card.id).\(index)")
                    }
                }
            }
        }.cardSurface()
    }
}

struct OriginalView: View {
    let revision: Revision
    let focus: SourceAnchor?
    @State private var photo: CGImage?
    @State private var compare = true
    @State private var unavailable = false
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: StudySession

    var body: some View {
        let latest = session.book.history(revision.document).first?.number ?? revision.number
        let anchored = focus.map { revision.resolves($0) } ?? false
        NavigationStack {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment:.leading,spacing:20) {
                        Text(revision.title).font(.title2.bold())
                        SourceMedia(revision:revision,controlID:"originAudio")
                        if revision.origin == .image {
                            DisclosureGroup("对照原图",isExpanded:$compare) {
                                if let photo {
                                    Image(photo,scale:1,label:Text("导入时的原图")).resizable().scaledToFit()
                                        .frame(maxHeight:210).accessibilityIdentifier("original.pixels")
                                } else if unavailable {
                                    Text("原图不可用，识别文字已保留。").font(.caption)
                                } else { ProgressView() }
                            }
                        }
                        ForEach(revision.sentences) { line in
                            VStack(alignment:.leading,spacing:7) {
                                Text(String(format:"%02d",line.id+1)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                if let focus, anchored, String(line.id) == focus.sentence {
                                    Highlight(source:focus).accessibilityIdentifier("original.focus")
                                        .padding(14).frame(maxWidth:.infinity,alignment:.leading)
                                        .background(Color.accentColor.opacity(0.11),in:RoundedRectangle(cornerRadius:12))
                                } else {
                                    Text(line.text).font(.system(.title3,design:.serif)).lineSpacing(4)
                                }
                            }.id(line.id)
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(20)
                }
                .safeAreaInset(edge:.top) {
                    VStack(alignment:.leading,spacing:4) {
                        Text("V\(revision.number)  ·  \(latest == revision.number ? "当前版本" : "历史版本，最新为 V\(latest)")")
                            .font(.headline).foregroundStyle(.tint).accessibilityIdentifier("original.version")
                        if focus != nil {
                            Text(anchored ? "已定位到收藏时的原句" : "定位失效，已保留原文供核对。").font(.footnote)
                        }
                    }.padding().frame(maxWidth:.infinity,alignment:.leading).background(.bar)
                }
                .task {
                    if revision.origin == .image, let url = session.pictureURL(revision.document) {
                        photo = await Task.detached { try? Scan(Data(contentsOf:url)).pixels }.value
                        unavailable = photo == nil
                    }
                    if anchored, let focus, let number = Int(focus.sentence) {
                        await Task.yield()
                        reader.scrollTo(number,anchor:.center)
                    }
                }
            }.navigationTitle("原文回看").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("original.done")
                } }
        }
    }
}
