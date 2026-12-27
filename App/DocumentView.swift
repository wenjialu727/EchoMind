import SwiftUI
import EchoCore

struct ChosenSpan: Identifiable {
    let source: SourceAnchor
    var id: SourceAnchor { source }
}

struct DocumentView: View {
    let document: String
    @EnvironmentObject private var session: StudySession
    @State private var editing: Revision?
    @State private var previous: Revision?
    @State private var rangeMode = false
    @State private var start: (Int, Int)?
    @State private var selection: ChosenSpan?
    @State private var translating: Sentence?
    @State private var error: String?
    @State private var notice: String?

    var body: some View {
        let history = session.book.history(document)
        Group {
            if let current = history.first {
                content(current, history:history).id(current.id)
                    .toolbar {
                        ToolbarItemGroup(placement:.topBarTrailing) {
                            Menu {
                                ForEach(history) { v in
                                    Button("V\(v.number) · \(v.title)") { previous = v }
                                        .accessibilityIdentifier("reader.open.\(v.number)")
                                }
                            } label: {
                                HStack(spacing:4) {
                                    Image(systemName:"clock.arrow.circlepath")
                                    Text("版本")
                                }.font(.subheadline.weight(.medium)).frame(minWidth:64,minHeight:44)
                            }.accessibilityIdentifier("reader.versions")
                            Button("编辑") { editing = current }.accessibilityIdentifier("reader.edit")
                        }
                    }
            } else {
                ContentUnavailableView("材料暂时不可用",systemImage:"doc.text")
            }
        }
        .toolbar(.visible, for:.navigationBar).navigationBarTitleDisplayMode(.inline)
        .sheet(item:$editing) { revision in
            MaterialEditor(original:revision) { v in
                start = nil; rangeMode = false
                notice = "已保存 V\(v.number)，可从顶部版本菜单回看旧文。"
            }
        }
        .sheet(item:$previous) { v in OriginalView(revision:v,focus:nil) }
        .sheet(item:$translating) { line in TranslationSheet(sentence:line) }
        .sheet(item:$selection) { choice in
            MeaningPicker(source:choice.source) { notice = $0 }
        }
        .problem($error)
    }

    private func content(_ version: Revision, history: [Revision]) -> some View {
        let lines = version.sentences
        let saved = Dictionary(grouping: session.book.marks.filter { $0.source.revision == version.id },
                               by: { $0.source.sentence })
        return ScrollView {
            VStack(alignment:.leading,spacing:14) {
                Text(version.title).font(.title.bold()).foregroundStyle(Ink.bodyText).lineLimit(3)
                SourceMedia(revision:version,editable:true,
                            blocked:selection != nil || translating != nil || previous != nil || editing != nil)
                HStack {
                    Text("V\(version.number)  ·  \(lines.count) 句  ·  \(saved.values.reduce(0) { $0 + $1.count }) 处收藏")
                        .font(.subheadline).foregroundStyle(Ink.secondaryText).accessibilityIdentifier("reader.info")
                    Spacer()
                    Button {
                        start = nil; notice = nil; rangeMode.toggle()
                    } label: {
                            Label(rangeMode ? "取消选择" : "选短语", systemImage:rangeMode ? "xmark" : "link")
                            .font(.subheadline.bold()).padding(.vertical,10).padding(.horizontal,12)
                            .background(Color.accentColor.opacity(0.1),in:Capsule())
                    }.accessibilityIdentifier("reader.phrase")
                }
                if rangeMode {
                    Label(start == nil ? "点选短语的第一个词。" : "再点同一句中的末词。",systemImage:"hand.tap")
                        .font(.subheadline.bold()).foregroundStyle(.tint)
                } else if let notice {
                    Label(notice,systemImage:"checkmark.circle.fill").font(.subheadline).foregroundStyle(.tint)
                        .accessibilityIdentifier("reader.notice")
                } else {
                    Text("点词确认释义。带下划线的表达已收藏。")
                        .font(.subheadline).foregroundStyle(Ink.secondaryText)
                }
                LazyVStack(alignment:.leading,spacing:14) {
                    ForEach(lines) { line in
                        sentenceView(line, version:version, marks:saved[String(line.id)] ?? [])
                    }
                }
            }.padding(18)
        }.background(Ink.canvas)
    }

    private func sentenceView(_ line: Sentence, version: Revision, marks: [Mark]) -> some View {
        VStack(alignment:.leading,spacing:5) {
            HStack {
                Text(String(format:"%02d",line.id+1)).font(.caption.monospacedDigit()).foregroundStyle(Ink.secondaryText)
                Spacer()
                if !marks.isEmpty {
                    Label("\(marks.count)",systemImage:"bookmark.fill").font(.caption).foregroundStyle(.tint)
                }
                if !rangeMode && !line.words.isEmpty {
                    Button { translating = line } label: {
                        Label("译句",systemImage:"character.bubble").font(.caption.bold()).frame(minHeight:28)
                    }.accessibilityIdentifier("translate.\(line.id)")
                }
            }
            if line.words.isEmpty { Text(line.text) }
            else {
                WordWrap {
                    ForEach(line.words) { w in
                        let match = marks.last { $0.source.start <= w.range.location
                            && $0.source.start + $0.source.count >= NSMaxRange(w.range) }
                        let active = start?.0 == line.id && start?.1 == w.id
                        Button {
                            if !rangeMode, let match {
                                selection = ChosenSpan(source:match.source)
                            } else {
                                choose(line, word:w, version:version)
                            }
                        } label: {
                            (Text(w.prefix) + Text(w.word).underline(match != nil)
                                .fontWeight(match != nil || active ? .bold : .regular)
                                .foregroundColor(match != nil ? Color.accentColor : Ink.bodyText) + Text(w.suffix))
                                .font(.system(.title3,design:.serif))
                                .fixedSize(horizontal:false,vertical:true)
                                .padding(.horizontal,3).frame(minHeight:38)
                                .background(active ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius:7))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityLabel(w.word)
                            .accessibilityIdentifier("token.\(line.id).\(w.id)")
                    }
                }
            }
        }.cardSurface()
    }

    private func choose(_ line: Sentence, word: WordSpan, version: Revision) {
        notice = nil
        if rangeMode && start == nil { start = (line.id,word.id); return }
        if let first = start, first.0 != line.id {
            error = StudyError.notPhrase.localizedDescription
            return
        }
        do {
            let span = try line.select(in:version.id,from:start?.1 ?? word.id,to:word.id)
            selection = ChosenSpan(source:span)
            start = nil; rangeMode = false
        } catch { self.error = error.localizedDescription }
    }
}

private struct WordWrap: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        positions(proposal.width?.isFinite == true ? (proposal.width ?? 320) : 320, subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let items = positions(bounds.width, subviews)
        for (s,rect) in zip(subviews,items.frames) {
            s.place(at: CGPoint(x:bounds.minX+rect.minX,y:bounds.minY+rect.minY),anchor:.topLeading,
                    proposal:ProposedViewSize(rect.size))
        }
    }
    private func positions(_ width: CGFloat, _ views: Subviews) -> (size:CGSize,frames:[CGRect]) {
        var x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0
        var frames = [CGRect]()
        for item in views {
            let size = item.sizeThatFits(ProposedViewSize(width:width,height:nil))
            if x > 0 && x + size.width > width { x = 0; y += height; height = 0 }
            frames.append(CGRect(origin:CGPoint(x:x,y:y),size:size))
            x += size.width
            height = max(height,size.height)
        }
        return (CGSize(width:width,height:y+height),frames)
    }
}

struct MeaningPicker: View {
    let source: SourceAnchor
    let completed: (String) -> Void
    @EnvironmentObject private var session: StudySession
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String?
    @State private var personal = ""
    @State private var filledText = ""
    @State private var discard = false
    @State private var replacement = ""
    @State private var confirmReplacement = false
    @State private var manual = false
    @State private var error: String?
    @State private var removing = false
    @FocusState private var typing: Bool
    private var existing: Mark? { session.book.at(source) }
    private var unsavedEdit: Bool {
        !personal.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && personal != filledText
    }
    private var options: [Sense] { session.book.candidates(source.selected,using:session.dictionary) }
    private var proposedMeaning: String {
        if manual || options.isEmpty {
            return personal.trimmingCharacters(in:.whitespacesAndNewlines)
        }
        return options.first { $0.id == selected }?.meaning ?? ""
    }
    private func editMeaning(_ text: String) {
        if unsavedEdit && personal != text {
            replacement = text
            confirmReplacement = true
            return
        }
        fillMeaning(text)
    }
    private func fillMeaning(_ text: String) {
        if text != personal { filledText = text }
        personal = text
        manual = true
        typing = true
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading, spacing:13) {
                    VStack(alignment:.leading,spacing:4) {
                        Text(source.selected).font(.system(.largeTitle,design:.serif,weight:.bold)).foregroundStyle(Ink.bodyText)
                        DictionaryNote(term:source.selected)
                    }
                    Highlight(source:source)
                    ContextPanel(input:ContextRequest(source),options:options) { id, gloss in
                        if let id {
                            selected = id; manual = false; typing = false
                        } else {
                            editMeaning(gloss)
                        }
                    }.id(source)
                    if !options.isEmpty {
                        HStack {
                            Text("选择词义").font(.headline)
                            Spacer()
                            if !manual {
                                Button("只记本句义") {
                                    editMeaning(personal)
                                }.frame(minHeight:44).accessibilityIdentifier("sense.manual")
                            }
                        }
                    }
                    ForEach(options) { sense in
                        Button {
                            selected = sense.id; manual = false; typing = false
                        } label: {
                            HStack(spacing:12) {
                                Image(systemName:!manual && selected == sense.id ? "checkmark.circle.fill" : "circle")
                                    .font(.title3).foregroundStyle(.tint)
                                Text(sense.part).foregroundStyle(Ink.secondaryText).fixedSize()
                                Text(sense.meaning).font(.headline).multilineTextAlignment(.leading)
                                    .fixedSize(horizontal:false,vertical:true)
                                Spacer()
                            }.cardSurface()
                        }.buttonStyle(.plain)
                            .overlay {
                                if !manual && selected == sense.id {
                                    RoundedRectangle(cornerRadius:19).stroke(Color.accentColor,lineWidth:1.6)
                                        .allowsHitTesting(false)
                                }
                            }.accessibilityIdentifier("sense." + sense.id)
                            .accessibilityAddTraits(!manual && selected == sense.id ? .isSelected : [])
                    }
                    WordDetails(term:source.selected,senses:options,editGloss:editMeaning)
                    Text("来自精编词条、ECDICT 和你的收藏。可从详情填入后编辑。")
                        .font(.footnote).foregroundStyle(Ink.secondaryText)
                    if existing != nil {
                        Button("移除此处收藏",role:.destructive) { removing = true }
                    }
                }.padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge:.bottom) {
                let meaning = proposedMeaning
                VStack(alignment:.leading,spacing:6) {
                    if manual || options.isEmpty {
                        // Keep the caret and the action in one keyboard-safe region.
                        // The editable text itself is the preview, even on short screens.
                        TextField("本句义",text:$personal,
                                  prompt:Text("只写原句中用到的意思").foregroundColor(Ink.secondaryText),
                                  axis:.vertical)
                            .lineLimit(1...3).focused($typing)
                            .padding(.horizontal,12).padding(.vertical,9).frame(minHeight:44)
                            .background(Ink.surface,in:RoundedRectangle(cornerRadius:12))
                            .overlay {
                                RoundedRectangle(cornerRadius:12)
                                    .stroke(typing ? Color.accentColor : Ink.secondaryText.opacity(0.6))
                                    .allowsHitTesting(false)
                            }
                            .accessibilityIdentifier("sense.custom")
                            .onAppear { if manual { typing = true } }
                        if meaning.count > 100 {
                            Text("请再删去 \(meaning.count - 100) 个字。")
                                .font(.footnote).foregroundStyle(Ink.attention)
                                .accessibilityIdentifier("sense.limit")
                        }
                    } else if !meaning.isEmpty {
                        Text("将保存 · \(meaning)").font(.subheadline).lineLimit(2)
                            .accessibilityIdentifier("sense.preview")
                    }
                    Button(existing == nil ? "确认并收藏" : "更新此处词义") { save() }
                        .buttonStyle(StudyButton())
                        .disabled(meaning.isEmpty || ((manual || options.isEmpty) && meaning.count > 100))
                        .accessibilityIdentifier("sense.save")
                }.padding(.horizontal,20).padding(.vertical,10).background(.bar)
            }
            .background(Ink.canvas)
            .navigationTitle("确认词义").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button("取消") {
                        if unsavedEdit { discard = true } else { dismiss() }
                    }.accessibilityIdentifier("sense.cancel")
                }
                ToolbarItem(placement:.keyboard) {
                    Button("收起键盘") { typing = false }
                }
            }
            .interactiveDismissDisabled(unsavedEdit)
            .confirmationDialog("替换刚刚填写的本句义？",isPresented:$confirmReplacement,titleVisibility:.visible) {
                Button("替换",role:.destructive) { fillMeaning(replacement) }
                Button("保留已填写的内容",role:.cancel) { manual = true; typing = true }
            } message: {
                Text(replacement)
            }
            .confirmationDialog("放弃刚刚填写的本句义？",isPresented:$discard,titleVisibility:.visible) {
                Button("放弃填写",role:.destructive) { dismiss() }
                Button("继续编辑",role:.cancel) { manual = true; typing = true }
                    .accessibilityIdentifier("sense.keep")
            }
            .onAppear { if selected == nil && !manual { selected = existing?.sense.id } }
            .confirmationDialog("移除此处收藏？其他出处会保留。", isPresented:$removing, titleVisibility:.visible) {
                Button("移除",role:.destructive) {
                    do {
                        try session.change { $0.unmark(source) }
                        completed("已移除此处收藏")
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
            }.problem($error)
        }
    }

    private func save() {
        let dictionary = session.dictionary
        let custom = manual || options.isEmpty
        do {
            try session.change { book in
                if custom { try book.define(personal,at:source,using:dictionary) }
                else if let id = selected { try book.confirm(id,at:source,using:dictionary) }
                else { throw StudyError.meaning }
            }
            completed("已收藏 \(source.selected) · \(session.book.at(source)?.sense.meaning ?? "")")
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
