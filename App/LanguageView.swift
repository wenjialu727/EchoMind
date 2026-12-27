import SwiftUI
import EchoCore
import Translation

struct LanguageSettings: View {
    @EnvironmentObject private var session: StudySession
    @Environment(\.dismiss) private var dismiss
    @AppStorage("context.origin") private var address = ContextClient.local
    @State private var field = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("语境与翻译") {
                    Text("点「AI 语境」才会发送所选表达、位置和所在的一句。句译只发送当前句。图片、全文、生词本和个人释义不会随请求发送。")
                    TextField("服务地址",text:$field).keyboardType(.URL).textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("使用模拟器所在 Mac 的服务") { field = ContextClient.local }
                    Text("默认连接本机语言服务。真机需配置可信的 HTTPS 服务，服务端可能将该句交给模型提供方。请勿在这里输入密钥。离线时可手选词义。")
                        .font(.footnote).foregroundStyle(Ink.secondaryText)
                }
                Section("听力和讲义") {
                    Text("图片、音频和讲义在本机处理。录音与导入音频和文字一起保留，PDF 只保存提取的文字与页码。短音频通过 Whisper tiny.en 生成初稿，噪声和口音可能造成错漏，请对照原声。")
                    ForEach(["Whisper","WhisperCpp"],id:\.self) { name in
                        if let url = Bundle.main.url(forResource:name+"-LICENSE",withExtension:"txt"),
                           let license = try? String(contentsOf:url,encoding:.utf8) {
                            DisclosureGroup(name == "Whisper" ? "Whisper 模型许可" : "whisper.cpp 许可") {
                                Text(license).font(.caption)
                            }
                        }
                    }
                }
                Section("离线词典") {
                    if let lex = session.dictionary.lexicon {
                        Text("\(lex.count) 个检索键 · 含变形词和短语")
                    } else {
                        Text("仅精编词条可用，请重新生成词典资源。")
                    }
                    Text("精编义项和示范例句由 EchoMind 提供。其余词条基于 ECDICT 筛选，含音标、分行释义和词形信息，部分字段可能缺失。cliché 和 résumé 释义为补写。")
                    Link("ECDICT · 39cfb96",destination:URL(string:"https://github.com/skywind3000/ECDICT/tree/39cfb9672c0906b63569e0453c2e6abfb9ab182a")!)
                    Link("用法参考 · Tatoeba CC0 1.0",destination:URL(string:"https://tatoeba.org/en/downloads")!)
                    if let url = Bundle.main.url(forResource:"ECDICT-LICENSE",withExtension:"txt"),
                       let license = try? String(contentsOf:url,encoding:.utf8) {
                        DisclosureGroup("MIT 许可声明") { Text(license).font(.caption) }
                    }
                }
            }.navigationTitle("语言与词典").navigationBarTitleDisplayMode(.inline)
                .onAppear { field = address }
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement:.confirmationAction) {
                        Button("完成") {
                            let clean = field.trimmingCharacters(in:.whitespacesAndNewlines)
                            do {
                                _ = try ContextClient.endpoint(clean)
                                address = clean
                                dismiss()
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                }.problem($error)
        }
    }
}

struct DictionaryNote: View {
    let term: String
    @EnvironmentObject private var session: StudySession

    var body: some View {
        let entries = session.dictionary.lexicon?.entries(term) ?? []
        if !entries.isEmpty {
            let exact = entries.first { $0.word == Reading.normalize(term) }
            let roots = entries.filter { $0.word != Reading.normalize(term) }.map(\.word)
            let sound = (exact ?? entries.first)?.phonetic ?? ""
            let labels = [sound.isEmpty ? "" : "/\(sound)/", roots.isEmpty ? "" : "原形 " + roots.joined(separator:" / ")]
            if labels.contains(where:{ !$0.isEmpty }) {
                Text(labels.filter { !$0.isEmpty }.joined(separator:"   ·   ")).font(.subheadline)
                    .foregroundStyle(Ink.secondaryText).accessibilityIdentifier("dict.note")
            }
        }
    }
}

struct WordDetails: View {
    let term: String
    let senses: [Sense]
    var editGloss: ((String) -> Void)? = nil
    @EnvironmentObject private var session: StudySession

    var body: some View {
        let entries = session.dictionary.lexicon?.entries(term) ?? []
        let examples = senses.compactMap { sense -> String? in
            if let sample = session.sample.lines.first(where:{ $0.sense.id == sense.id }) { return sample.anchor.snapshot }
            return sense.clue.hasSuffix(".") ? sense.clue : nil
        }
        if !entries.isEmpty || !examples.isEmpty {
            DisclosureGroup("词典详情") {
                VStack(alignment:.leading,spacing:8) {
                    ForEach(entries,id:\.word) { item in
                        Text([item.word,item.phonetic.isEmpty ? "" : "/\(item.phonetic)/"].joined(separator:"  ")).bold()
                        ForEach(Array(item.glosses.enumerated()),id:\.offset) { _, line in
                            if let editGloss {
                                Button { editGloss(LexicalEntry.splitGloss(line).meaning) } label: {
                                    HStack(alignment:.firstTextBaseline) {
                                        Text(line).foregroundStyle(Ink.bodyText)
                                            .multilineTextAlignment(.leading)
                                        Spacer(minLength:8)
                                        Image(systemName:"square.and.pencil")
                                    }.frame(minHeight:44)
                                }.accessibilityHint("填入本句义，编辑后再确认")
                            } else {
                                Text(line)
                            }
                        }
                        Text(["résumé","cliché"].contains(item.word) ? "EchoMind 补写" : "ECDICT")
                            .font(.caption).foregroundStyle(Ink.secondaryText)
                        if let usage = item.usage, let gap = usage.firstIndex(of:" ") {
                            Text(String(usage[usage.index(after:gap)...])).font(.system(.body,design:.serif))
                            Text("用法参考 · Tatoeba CC0 \(String(usage[..<gap])) · 未按义项匹配")
                                .font(.caption).foregroundStyle(Ink.secondaryText)
                        }
                    }
                    if EnglishReference.endpoint(term) != nil {
                        Divider()
                        EnglishLookup(term:term).id(term)
                    }
                    if !examples.isEmpty {
                        Divider()
                        Text("示范例句").bold()
                        ForEach(examples,id:\.self) { Text($0) }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.top,8)
            }.font(.subheadline)
        }
    }
}

struct ContextPanel: View {
    let input: ContextRequest
    let options: [Sense]
    let apply: (String?,String) -> Void
    @AppStorage("context.origin") private var address = ContextClient.local
    @State private var reply: ContextReply?
    @State private var failure: String?
    @State private var requestID: UUID?
    @State private var settings = false
    @State private var systemTranslation = false

    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:10) {
                if requestID != nil {
                    ProgressView().controlSize(.small)
                    Button("取消请求") { requestID = nil }.accessibilityIdentifier("context.stop")
                } else {
                    Button {
                        failure = nil
                        reply = nil
                        requestID = UUID()
                    } label: {
                        Label(input.term == nil ? "AI 句译" : "AI 语境",systemImage:"sparkles")
                    }.accessibilityIdentifier("context.ask")
                    if #available(iOS 17.4, *) {
                        Button("系统翻译") { systemTranslation = true }
                            .translationPresentation(isPresented:$systemTranslation,text:input.term ?? input.sentence)
                    }
                }
                Spacer()
                Button { settings = true } label: {
                    Image(systemName:"slider.horizontal.3").frame(minWidth:44,minHeight:44)
                }.accessibilityLabel("语言服务设置")
            }.font(.subheadline.bold())
            if let reply {
                VStack(alignment:.leading,spacing:8) {
                    Text(reply.model + "  ·  " + (reply.status == "uncertain" ? "请手选或填写本句义" : "AI 建议，仅供参考"))
                        .font(.caption.weight(.medium)).foregroundStyle(Ink.secondaryText)
                        .accessibilityIdentifier(reply.status == "uncertain" ? "context.uncertain" : "context.model")
                    if let gloss = reply.gloss { Text(gloss).font(.headline).foregroundStyle(.tint) }
                    if let reason = reply.reason { Text(reason).font(.subheadline) }
                    if let translation = reply.translation {
                        Text(translation).font(.body).accessibilityIdentifier("context.translation")
                    }
                    if let gloss = reply.gloss {
                        let matching = options.first { $0.id == reply.choice }
                        let exact = matching?.meaning == gloss
                        Button(exact ? "选中「\(gloss)」" : "填入本句义「\(gloss)」后编辑") {
                            apply(exact ? matching?.id : nil,gloss)
                        }.font(.subheadline.bold()).accessibilityIdentifier("context.apply")
                        if let matching, !exact {
                            Button("选用词典原义「\(matching.meaning)」") {
                                apply(matching.id,matching.meaning)
                            }.font(.subheadline)
                                .accessibilityIdentifier("context.dictionary")
                        }
                    }
                }.cardSurface()
            } else if let failure {
                Text(failure).font(.footnote).foregroundStyle(Ink.secondaryText).accessibilityIdentifier("context.failed")
            } else if requestID == nil {
                Text("仅发送本句\(input.term == nil ? "" : "与选词")至 \(address == ContextClient.local ? "本机语言服务" : URL(string:address)?.host ?? "语言服务")")
                    .lineLimit(2).font(.caption).foregroundStyle(Ink.secondaryText)
            }
        }
        .sheet(isPresented:$settings) { LanguageSettings() }
        .onChange(of:address) { _, _ in requestID = nil; reply = nil; failure = nil }
        .onDisappear { requestID = nil }
        .task(id:requestID) {
            guard let token = requestID else { return }
            do {
                let result = try await ContextClient.fetch(input,address:address,options:options)
                guard !Task.isCancelled, requestID == token else { return }
                reply = result
            } catch {
                guard !Task.isCancelled, requestID == token else { return }
                if input.term == nil, (error as? ContextFailure) == .unavailable {
                    failure = "暂时连不上语言服务。请检查服务地址，或关闭后继续阅读。"
                } else {
                    failure = error.localizedDescription
                }
            }
            requestID = nil
        }
    }
}

struct TranslationSheet: View {
    let sentence: Sentence
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    Text(sentence.text).font(.system(.title2,design:.serif)).foregroundStyle(Ink.bodyText).lineSpacing(5)
                    ContextPanel(input:ContextRequest(sentence:sentence.text),options:[]) { _,_ in }
                }.padding(20)
            }.background(Ink.canvas)
                .navigationTitle("句子翻译").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("translation.done")
                } }
        }.presentationDetents([.medium,.large])
    }
}

private struct EnglishLookup: View {
    let term: String
    @State private var request: UUID?
    @State private var entry: EnglishReference?
    @State private var note: String?

    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            if let entry {
                Text("英英释义 · \(entry.word)").font(.headline)
                ForEach(Array(entry.glosses.enumerated()),id:\.offset) { index, gloss in
                    Text(gloss).accessibilityIdentifier("online.gloss.\(index)")
                }
                HStack {
                    Text("Free Dictionary API")
                    if let url = entry.source { Link("来源",destination:url) }
                    if let url = entry.license { Link(entry.attribution ?? "许可",destination:url) }
                }.font(.caption)
            } else {
                Button(request == nil ? "联网查英义" : "取消查询") {
                    note = nil
                    request = request == nil ? UUID() : nil
                }.accessibilityIdentifier("online.lookup")
                Text(note ?? "只发送单词 \(term) 到 api.dictionaryapi.dev").font(.caption).foregroundStyle(Ink.secondaryText)
                    .accessibilityIdentifier("online.status")
            }
        }.task(id:request) {
            guard let token = request else { return }
            defer { if token == request { request = nil } }
            do {
                let item = try await EnglishReference.fetch(term)
                if token == request && !Task.isCancelled { entry = item }
            } catch {
                if token == request && !Task.isCancelled {
                    note = (error as? EnglishError ?? .offline).localizedDescription
                }
            }
        }
    }
}
