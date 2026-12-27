import SwiftUI
import EchoCore

struct LibraryView: View {
    @EnvironmentObject private var session: StudySession
    @State private var path: [String] = []
    @State private var creating = false
    @State private var languages = false
    @State private var created: String?
    @State private var query = ""
    @Environment(\.colorScheme) private var mode

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Image(systemName:"book.pages.fill").foregroundStyle(.tint)
                        Text("EchoMind").font(.system(.title, design:.rounded, weight:.bold))
                        Spacer()
                        Button { languages = true } label: {
                            Image(systemName:"gearshape").font(.title3).frame(width:36,height:42)
                        }.accessibilityLabel("语言与词典")
                        Button { creating = true } label: {
                            Label("新建", systemImage:"plus").font(.headline).padding(.horizontal, 15).padding(.vertical, 10)
                                .foregroundStyle(.white).background(Ink.pine, in: Capsule())
                        }.accessibilityIdentifier("home.new")
                    }.font(.title2)
                    if let latest = session.book.latest.first {
                        Button { path.append(latest.document) } label: {
                            banner(heading: "继续阅读  /  V\(latest.number)", title: latest.title,
                                   note: "\(latest.sentences.count) 句   ·   \(session.book.history(latest.document).count) 个版本")
                        }.buttonStyle(.plain).accessibilityIdentifier("home.recent")
                        HStack {
                            Text("我的材料").font(.title3.bold())
                            Spacer()
                            sampleLink
                        }
                        if session.book.latest.count > 2 {
                            TextField("搜索标题或正文",text:$query).textFieldStyle(.roundedBorder)
                        }
                        LazyVStack(spacing: 12) {
                            ForEach(session.book.latest.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
                                || $0.body.localizedCaseInsensitiveContains(query) }) { v in
                                Button { path.append(v.document) } label: {
                                    HStack(spacing: 14) {
                                        Image(systemName: "doc.text").font(.title2).foregroundStyle(.tint)
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(v.title).font(.headline).lineLimit(1)
                                            Text(v.body).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                                        }
                                        Spacer()
                                        Text("V\(v.number)").font(.caption.bold()).foregroundStyle(.tint)
                                    }.cardSurface()
                                }.buttonStyle(.plain)
                            }
                        }
                    } else {
                        NavigationLink { ReaderScene(reading: session.sample) } label: {
                            banner(heading:"TRAVEL  /  01", title:session.sample.title, note:"打开样文  ·  4 个语境")
                        }.buttonStyle(.plain).accessibilityIdentifier("home.sample")
                        Text("读自己的英文材料").font(.title3.bold())
                        VStack(alignment: .leading, spacing: 18) {
                            step("text.book.closed", "导入讲义或听力片段", "粘贴英文，或导入图片、TXT、PDF 和音频。")
                            Divider()
                            step("bookmark", "确认在原句中的意思", "同一个表达的不同用法分别收藏。")
                            Divider()
                            step("arrow.uturn.backward", "回到当时的原文", "即使改过文章，也能从复习题找回出处。")
                        }.cardSurface()
                    }
                }.padding(.horizontal,19).padding(.vertical,16)
            }
            .background((mode == .dark ? Color(uiColor:.systemGroupedBackground) : Ink.paper).ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for:.navigationBar)
            .navigationDestination(for: String.self) { id in DocumentView(document:id) }
            .sheet(isPresented:$languages) { LanguageSettings() }
            .sheet(isPresented:$creating, onDismiss: {
                if let id = created { path.append(id); created = nil }
            }) {
                MaterialEditor(original:nil) { created = $0.document }
            }
        }
    }

    private var sampleLink: some View {
        NavigationLink { ReaderScene(reading:session.sample) } label: {
            Label("样文", systemImage:"book.pages")
        }.accessibilityIdentifier("home.sample")
    }

    private func banner(heading: String, title: String, note: String) -> some View {
        VStack(alignment:.leading,spacing:10) {
            Text(heading).tracking(1.3).font(.caption.bold()).foregroundStyle(Ink.mint)
            Text(title).font(.title.bold()).lineLimit(2)
            Text(note).font(.subheadline).foregroundStyle(.white.opacity(0.9))
        }.foregroundStyle(.white).padding(.leading,21).padding(.trailing,84).padding(.vertical,24)
            .frame(maxWidth:.infinity,minHeight:160,alignment:.leading)
            .background {
                Landscape().overlay(LinearGradient(colors:[Ink.pine.opacity(0.58),.clear],
                                                   startPoint:.leading,endPoint:.trailing)).accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius:24))
    }

    private func step(_ icon: String, _ title: String, _ description: String) -> some View {
        HStack(alignment:.top,spacing:14) {
            Image(systemName:icon).font(.title3).frame(width:29).foregroundStyle(.tint)
            VStack(alignment:.leading,spacing:5) {
                Text(title).font(.headline)
                Text(description).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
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
    @FocusState private var typing: Bool

    init(original: Revision?, didSave: @escaping (Revision) -> Void) {
        self.original = original
        self.didSave = didSave
        _name = State(initialValue:original?.title ?? "")
        _text = State(initialValue:original?.body ?? "")
    }

    private var changed: Bool { draft != nil || text != (original?.body ?? "") || name != (original?.title ?? "") }

    var body: some View {
        NavigationStack {
            VStack(alignment:.leading, spacing:12) {
                if original == nil {
                    ImportBar(text:$text,draft:$draft,error:$error,loading:$working,recognizing:$recognizing)
                }
                if !typing || draft?.audio == nil {
                    TextField("标题（留空自动生成）",text:$name).font(.headline)
                        .accessibilityIdentifier("editor.title").padding(14)
                        .background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:14))
                }
                HStack {
                    Text("英文正文").font(.headline)
                    Spacer()
                    if !text.isEmpty {
                        Button("清空草稿") { text = "" }.font(.subheadline)
                            .accessibilityIdentifier("editor.clear")
                    }
                    PasteButton(payloadType:String.self) { strings in
                        if let value = strings.first { text += (text.isEmpty ? "" : "\n") + value }
                    }.labelStyle(.iconOnly).accessibilityLabel("粘贴到末尾").accessibilityIdentifier("editor.paste")
                }.disabled(recognizing)
                TextEditor(text:$text).scrollContentBackground(.hidden)
                    .disabled(recognizing)
                    .font(.system(.body,design:.serif)).lineSpacing(5)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .focused($typing).accessibilityIdentifier("editor.text")
                    .padding(10).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:15))
                HStack {
                    Text(original == nil ? "仅保存在本机" : "保存为新版本，保留旧文和收藏")
                    Spacer()
                    Text("\(text.count) / 20000").monospacedDigit()
                }.font(.caption).foregroundStyle(.secondary)
            }.padding().disabled(working)
                .background(Color(uiColor:.systemGroupedBackground))
                .navigationTitle(original == nil ? "新建材料" : "校对原文").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) {
                        Button("取消") { if changed { discard = true } else { dismiss() } }.disabled(working)
                    }
                    ToolbarItem(placement:.confirmationAction) {
                        Button("保存") { save() }.disabled(working || recognizing || !changed || text.isEmpty || text.count > 20_000)
                            .accessibilityIdentifier("editor.save")
                    }
                    ToolbarItemGroup(placement:.keyboard) {
                        Spacer()
                        Button("收起键盘") { typing = false }
                    }
                }
                .interactiveDismissDisabled(changed || working)
                .confirmationDialog("放弃未保存的编辑？",isPresented:$discard,titleVisibility:.visible) {
                    Button("放弃更改",role:.destructive) { dismiss() }
                    Button("继续编辑",role:.cancel) {}
                }
                .problem($error)
        }
    }

    private func save() {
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
