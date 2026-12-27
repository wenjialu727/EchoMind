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
        let filtered = cards.filter { query.isEmpty || $0.sense.term.localizedCaseInsensitiveContains(query)
            || $0.sense.meaning.localizedCaseInsensitiveContains(query) }
        NavigationStack {
            ScrollView {
                LazyVStack(alignment:.leading,spacing:15) {
                    if cards.isEmpty {
                        ContentUnavailableView {
                            Label("还没有收藏",systemImage:"bookmark")
                        } description: {
                            Text("从样文或自己的材料开始，确认一个单词或短语在原句中的意思。")
                        } actions: {
                            Button("去阅读") { session.tab = .read }
                                .buttonStyle(StudyButton()).accessibilityIdentifier("book.read")
                        }.padding(.top,36)
                    } else {
                        HStack {
                            Text("\(cards.count) 个词义 · \(session.book.marks.count) 处原文")
                                .font(.subheadline).foregroundStyle(Ink.secondaryText).accessibilityIdentifier("book.count")
                            Spacer()
                            Button { query = ""; session.tab = .review } label: {
                                Label("今日学习",systemImage:"arrow.right.circle.fill").labelStyle(.titleAndIcon)
                                    .font(.subheadline.bold()).padding(.horizontal,12).frame(minHeight:42)
                                    .background(Color.accentColor.opacity(0.1),in:Capsule())
                            }.accessibilityIdentifier("book.today")
                        }
                        if cards.count >= 2 || !query.isEmpty {
                            StudySearch(prompt:"查找表达或释义",query:$query)
                        }
                        if filtered.isEmpty { NoMatches(query:$query) }
                        ForEach(filtered) { card in
                            entry(card)
                        }
                    }
                }.padding(18)
            }.background(Ink.canvas)
                .scrollDismissesKeyboard(.immediately)
                .onDisappear { query = "" }
                .onChange(of:cards.isEmpty) { _, empty in if empty { query = "" } }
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
        return VStack(alignment:.leading,spacing:9) {
            HStack(alignment:.firstTextBaseline) {
                Text(card.sense.term).font(.system(.title2,design:.serif,weight:.bold))
                Spacer()
                Text("\(card.sources.count) 处").font(.caption.bold()).foregroundStyle(Ink.secondaryText)
                Button {
                    do { try session.change { $0.pause(card.id,paused:!paused) } }
                    catch { self.error = error.localizedDescription }
                } label: {
                    Image(systemName:paused ? "play.circle.fill" : "pause.circle")
                        .font(.title3).frame(width:42,height:42)
                }.accessibilityLabel(paused ? "恢复此义项" : "暂停此义项")
                    .accessibilityIdentifier("pause." + card.id)
            }
            if paused { Text("已暂停复习 · 点右上角恢复").font(.caption).foregroundStyle(Ink.secondaryText) }
            DictionaryNote(term:card.sense.term)
            Text(card.sense.part + "  " + card.sense.meaning).font(.headline).foregroundStyle(.tint)
            WordDetails(term:card.sense.term,senses:session.dictionary.lookup(card.sense.term))
            ForEach(Array(card.sources.enumerated()),id:\.element) { index, source in
                if let v = session.book.revision(source.revision) {
                    Divider()
                    Highlight(source:source)
                    HStack {
                        Text("材料 · \(v.title)").lineLimit(1)
                        Text("V\(v.number)").fixedSize()
                    }.font(.caption).foregroundStyle(Ink.secondaryText)
                    HStack {
                        Button { showOriginal = ChosenSpan(source:source) } label: {
                            Label(v.origin == .audio ? "回听原声" : "回看原文",systemImage:v.origin == .audio ? "waveform" : "arrow.uturn.backward")
                                .font(.subheadline.bold()).frame(minHeight:42)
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
    @State private var quarterTurns = 0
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
                                    let directions: [Image.Orientation] = [.up, .right, .down, .left]
                                    let aspect = CGFloat(photo.width) / CGFloat(photo.height)
                                    VStack(spacing:8) {
                                        Image(photo,scale:1,orientation:directions[quarterTurns],label:Text("导入时的原图"))
                                            .resizable()
                                            .aspectRatio(quarterTurns.isMultiple(of:2) ? aspect : 1 / aspect,contentMode:.fit)
                                            .accessibilityIdentifier("original.pixels")
                                            .frame(maxHeight:210)
                                        Button { quarterTurns = (quarterTurns + 1) % directions.count } label: {
                                            Label("旋转查看",systemImage:"rotate.right")
                                                .font(.subheadline.bold()).frame(minHeight:44)
                                        }
                                        .accessibilityValue(Text(verbatim:"\(quarterTurns * 90)°"))
                                        .accessibilityIdentifier("original.rotate")
                                    }
                                } else if unavailable {
                                    Text("原图不可用，识别文字已保留。").font(.caption)
                                } else { ProgressView() }
                            }
                        }
                        ForEach(revision.sentences) { line in
                            VStack(alignment:.leading,spacing:7) {
                                Text(String(format:"%02d",line.id+1)).font(.caption.monospacedDigit()).foregroundStyle(Ink.secondaryText)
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
                .background(Ink.canvas)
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
