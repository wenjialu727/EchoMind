import SwiftUI
import EchoCore

struct LibraryView: View {
    @EnvironmentObject private var session: StudySession
    @State private var path: [String] = []
    @State private var creating = false
    @State private var languages = false
    @State private var created: String?
    @State private var query = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let library = session.book.latest
        let visible = library.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
            || $0.body.localizedCaseInsensitiveContains(query) }
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing:6) {
                        Image(systemName:"book.pages.fill").foregroundStyle(.tint)
                        Text("EchoMind").font(.system(.title, design:.rounded, weight:.bold)).foregroundStyle(Ink.bodyText)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .accessibilityIdentifier("home.brand")
                        Spacer(minLength:0)
                        Button { languages = true } label: {
                            Image(systemName:"gearshape").font(.title3).frame(width:44,height:44)
                        }.accessibilityLabel("语言与词典")
                        Button { creating = true } label: {
                            HStack(spacing:5) {
                                Image(systemName:"plus")
                                if !typeSize.isAccessibilitySize { Text("新建") }
                            }.font(.headline).lineLimit(1).padding(.horizontal,14).frame(minWidth:44,minHeight:44)
                                .foregroundStyle(Ink.actionText).background(Color.accentColor, in: Capsule())
                                .accessibilityLabel("新建材料")
                        }.accessibilityIdentifier("home.new")
                    }.font(.title2)
                    if let latest = library.first {
                        Button { path.append(latest.document) } label: {
                            banner(heading: (latest.origin == .audio ? "继续精听" : "继续阅读") + "  /  V\(latest.number)", title: latest.title,
                                   note: "\(latest.sentences.count) 句   ·   \(session.book.history(latest.document).count) 个版本")
                        }.buttonStyle(.plain).accessibilityIdentifier("home.recent")
                        HStack {
                            Text("我的材料 · \(library.count)").font(.title3.bold())
                            Spacer()
                            sampleLink
                        }
                        if library.count > 2 {
                            StudySearch(prompt:"搜索标题或正文",query:$query)
                        }
                        if visible.isEmpty { NoMatches(query:$query) }
                        LazyVStack(spacing: 12) {
                            ForEach(visible) { v in
                                Button { path.append(v.document) } label: {
                                    HStack(spacing: 14) {
                                        Image(systemName:icon(v)).font(.title3).foregroundStyle(.tint)
                                            .frame(width:40,height:40).background(Color.accentColor.opacity(0.09),in: Circle())
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(v.title).font(.headline).lineLimit(1)
                                            Text(v.body).font(.subheadline).foregroundStyle(Ink.secondaryText).lineLimit(2)
                                        }
                                        Spacer()
                                        Text("V\(v.number)").font(.caption.bold()).foregroundStyle(.tint).fixedSize()
                                    }.cardSurface()
                                }.buttonStyle(.plain)
                            }
                        }
                    } else {
                        NavigationLink { ReaderScene(reading: session.sample) } label: {
                            banner(heading:"同词不同义  /  01", title:session.sample.title, note:"打开样文，比较 4 个语境 →")
                        }.buttonStyle(.plain).accessibilityIdentifier("home.sample")
                        Text("用自己的材料学习").font(.title3.bold())
                        VStack(alignment: .leading, spacing: 18) {
                            step("waveform", "新建材料", "粘贴英文，或导入讲义、图片和短音频。")
                            Divider()
                            step("bookmark", "确认在原句中的意思", "同一个表达的不同用法分别收藏。")
                            Divider()
                            step("arrow.uturn.backward", "复习时回到原句", "保留收藏时的版本，还能重听原声片段。")
                        }.cardSurface()
                    }
                }.padding(.horizontal,19).padding(.vertical,16)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Ink.canvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for:.navigationBar)
            .navigationDestination(for: String.self) { id in DocumentView(document:id) }
            .sheet(isPresented:$languages) { LanguageSettings() }
            .sheet(isPresented:$creating, onDismiss: {
                if let id = created { query = ""; path.append(id); created = nil }
            }) {
                MaterialEditor(original:nil) { created = $0.document }
            }
        }
    }

    private func icon(_ version: Revision) -> String {
        switch version.origin {
        case .audio: return "waveform"
        case .image: return "photo"
        case .pdf: return "doc.richtext"
        default: return "doc.text"
        }
    }

    private var sampleLink: some View {
        NavigationLink { ReaderScene(reading:session.sample) } label: {
            Label("样文", systemImage:"book.pages")
        }.accessibilityIdentifier("home.sample")
    }

    private func banner(heading: String, title: String, note: String) -> some View {
        VStack(alignment:.leading,spacing:10) {
            Text(heading).tracking(1.3).font(.caption.bold()).foregroundStyle(Ink.sand)
            Text(title).font(.title.bold()).lineLimit(2)
            Text(note).font(.subheadline).foregroundStyle(.white)
        }.foregroundStyle(.white).padding(.leading,21).padding(.trailing,84).padding(.vertical,24)
            .frame(maxWidth:.infinity,minHeight:160,alignment:.leading)
            .background {
                Landscape().accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius:24))
    }

    private func step(_ icon: String, _ title: String, _ description: String) -> some View {
        HStack(alignment:.top,spacing:14) {
            Image(systemName:icon).font(.title3).frame(width:29).foregroundStyle(.tint)
            VStack(alignment:.leading,spacing:5) {
                Text(title).font(.headline)
                Text(description).font(.subheadline).foregroundStyle(Ink.secondaryText).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
}

struct MaterialEditor: View {
    let original: Revision?
    let didSave: (Revision) -> Void
    @EnvironmentObject private var session: StudySession
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var text: String
    @State private var error: String?
    @State private var discard = false
    @State private var draft: ImportDraft?
    @State private var working = false
    @State private var recognizing = false
    @State private var cleared: String?
    private enum Field: Hashable { case title, body }
    @FocusState private var focus: Field?

    init(original: Revision?, didSave: @escaping (Revision) -> Void) {
        self.original = original
        self.didSave = didSave
        _name = State(initialValue:original?.title ?? "")
        _text = State(initialValue:original?.body ?? "")
    }

    private var changed: Bool { draft != nil || text != (original?.body ?? "") || name != (original?.title ?? "") }
    private var hasDraft: Bool { changed || cleared != nil }
    private var saveNote: String {
        if let draft { return draft.saveNote }
        guard let original else { return "仅保存在本机" }
        switch original.origin {
        case .image: return "另存新版，保留原图、旧文和收藏"
        case .audio: return "另存新版，保留原声、旧文和收藏"
        default: return "保存为新版本，保留旧文和收藏"
        }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment:.leading, spacing:12) {
                if original == nil {
                    ImportBar(text:$text,draft:$draft,error:$error,loading:$working,recognizing:$recognizing)
                }
                if focus != .body || draft?.audio == nil {
                    TextField("标题",text:$name,
                              prompt:Text("标题（留空自动生成）").foregroundColor(Ink.secondaryText))
                        .font(.headline)
                        .focused($focus,equals:.title)
                        .accessibilityIdentifier("editor.title").padding(14)
                        .background(Ink.surface,in:RoundedRectangle(cornerRadius:14))
                }
                HStack {
                    Text("英文正文").font(.headline)
                    Spacer()
                    if !text.isEmpty {
                        Button("清空正文") { cleared = text; text = "" }.font(.subheadline)
                            .accessibilityIdentifier("editor.clear")
                    } else if let backup = cleared {
                        Button("撤销清空") { text = backup; cleared = nil }.font(.subheadline.bold())
                            .accessibilityIdentifier("editor.undo")
                    }
                    PasteButton(payloadType:String.self) { strings in
                        if let value = strings.first { text += (text.isEmpty ? "" : "\n") + value }
                    }.labelStyle(.iconOnly).accessibilityLabel("粘贴到末尾").accessibilityIdentifier("editor.paste")
                }.disabled(recognizing)
                TextEditor(text:$text).scrollContentBackground(.hidden)
                    .disabled(recognizing)
                    .font(.system(.body,design:.serif)).lineSpacing(5)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .focused($focus,equals:.body).accessibilityIdentifier("editor.text")
                    .padding(10).background(Ink.surface,in:RoundedRectangle(cornerRadius:15))
                HStack {
                    Text(saveNote).accessibilityIdentifier("editor.saveNote")
                    Spacer()
                    Text("\(text.count) / 20000").monospacedDigit()
                }.font(.caption).foregroundStyle(Ink.secondaryText)
            }.padding().disabled(working)
                .background(Ink.canvas)
                .onChange(of:draft?.kind) { _, _ in cleared = nil }
                .onChange(of:text) { _, value in if !value.isEmpty { cleared = nil } }
                .navigationTitle(original == nil ? "新建材料" : "校对原文").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) {
                        Button("取消") { if hasDraft { discard = true } else { dismiss() } }
                            .disabled(working).accessibilityIdentifier("editor.cancel")
                    }
                    ToolbarItem(placement:.confirmationAction) {
                        Button("保存") { save() }.disabled(working || recognizing || !changed || text.isEmpty || text.count > 20_000)
                            .accessibilityIdentifier("editor.save")
                    }
                    ToolbarItemGroup(placement:.keyboard) {
                        Spacer()
                        Button("收起键盘") { focus = nil }
                    }
                }
                .interactiveDismissDisabled(hasDraft || working)
                .alert("放弃未保存的编辑？",isPresented:$discard) {
                    Button("放弃更改",role:.destructive) { dismiss() }
                    Button("继续编辑",role:.cancel) {}.accessibilityIdentifier("editor.keep")
                }
                .problem($error)
        }
    }

    private func save() {
        guard !working && !recognizing else { return }
        working = true
        Task {
            defer { working = false }
            do {
                let saved: Revision
                if let draft {
                    saved = try await session.store(draft,title:name,corrected:text)
                } else {
                    saved = try session.change { try $0.save(title:name,body:text,editing:original) }
                }
                didSave(saved)
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}
