import SwiftUI
import AVFoundation
import EchoCore

struct StudyRound: Identifiable {
    let first: Lesson
    var batch: PracticeBatch?
    var id: String { first.id }
}

struct StudyPlayer: View {
    @EnvironmentObject private var session: StudySession
    @Environment(\.dismiss) private var dismiss
    @State private var lesson: Lesson
    @State private var batch: PracticeBatch?
    @State private var tail: [StudyItem]
    @State private var result: StudyResult?
    @State private var error: String?
    @State private var original = false
    @State private var spelling = ""
    @State private var retry = false
    @State private var speaker = AVSpeechSynthesizer()
    @FocusState private var typing: Bool

    init(round: StudyRound) {
        _lesson = State(initialValue:round.first)
        _batch = State(initialValue:round.batch)
        _tail = State(initialValue:Array((round.batch?.items ?? []).dropFirst()))
    }

    private var item: StudyItem { lesson.item }
    private var sense: Sense { item.sense }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:17) {
                    HStack {
                        Label(item.label,systemImage:item.source == nil ? "books.vertical" : "bookmark")
                            .foregroundStyle(.tint)
                        Spacer()
                        Text(lesson.drill == nil ? lesson.format.title : "自由加练").foregroundStyle(Ink.secondaryText)
                    }.font(.subheadline.bold())
                    if let batch, batch.pageCount > 1 {
                        Text("本批 \(batch.rangeLabel) · 共 \(batch.total) 项")
                            .font(.footnote).foregroundStyle(Ink.secondaryText).accessibilityIdentifier("batch.progress")
                    }
                    if lesson.answerSeen && result == nil {
                        Text("今天已看过答案，本题不计独立答对，明天再练。")
                            .font(.subheadline).foregroundStyle(Ink.secondaryText).accessibilityIdentifier("study.seen")
                    }
                    if lesson.format == .spelling && result == nil { spellingTask }
                    else { prompt }
                    if let result { feedback(result) }
                    else if lesson.format != .spelling { controls }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(19)
            }.id(lesson.id)
            .background(Ink.canvas)
            .navigationTitle(lesson.drill?.title ?? lesson.format.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button(result == nil ? "退出" : "返回") { dismiss() }.accessibilityIdentifier("quiz.done")
                }
                ToolbarItem(placement:.topBarTrailing) {
                    if lesson.format != .spelling || result != nil {
                        Button { speak() } label: {
                            Image(systemName:"speaker.wave.2.fill").frame(width:38,height:40)
                        }.accessibilityLabel("系统朗读").accessibilityIdentifier("study.speak")
                    }
                }
            }
            .sheet(isPresented:$original) {
                if let source = item.source, let version = session.book.revision(source.revision) {
                    OriginalView(revision:version,focus:source)
                }
            }
            .onDisappear { speaker.stopSpeaking(at:.immediate) }
            .problem($error)
        }
    }

    @ViewBuilder private var prompt: some View {
        if lesson.format == .choice && result == nil {
            Text("这里的 \(item.source?.selected ?? sense.term) 是什么意思？").font(.title2.bold())
        } else {
            VStack(alignment:.leading,spacing:6) {
                Text(sense.term).font(.system(.largeTitle,design:.serif,weight:.bold))
                    .accessibilityIdentifier("study.term")
                DictionaryNote(term:sense.term)
            }
        }
        if let source = item.source {
            Highlight(source:source).cardSurface().accessibilityIdentifier("study.source")
            if let revision = session.book.revision(source.revision), revision.origin == .audio {
                SourceMedia(revision:revision,blocked:original)
                    .accessibilityHidden(original)
            }
        } else if let example = lesson.example(in:session.dictionary) {
            VStack(alignment:.leading,spacing:9) {
                Text("示范例句").font(.caption.bold()).foregroundStyle(Ink.secondaryText)
                Text(example).font(.system(.title3,design:.serif)).lineSpacing(5)
            }.cardSurface()
        } else if let usage = session.dictionary.lexicon?.entries(sense.term).compactMap(\.usage).first,
                  let gap = usage.firstIndex(of:" ") {
            VStack(alignment:.leading,spacing:9) {
                Text("用法参考 · 未按义项匹配").font(.caption).foregroundStyle(Ink.secondaryText)
                Text(String(usage[usage.index(after:gap)...])).font(.system(.title3,design:.serif))
            }.cardSurface()
        }
    }

    @ViewBuilder private var controls: some View {
        switch lesson.format {
        case .choice:
            ForEach(lesson.options) { option in
                Button { answer(.choice(option.id)) } label: {
                    HStack {
                        Text(option.part).foregroundStyle(Ink.secondaryText)
                        Text(option.meaning).font(.headline)
                        Spacer()
                    }.cardSurface()
                }.buttonStyle(.plain).accessibilityIdentifier("choice." + option.id)
            }
            assistance
        case .introduction, .recall:
            if lesson.revealed {
                VStack(alignment:.leading,spacing:11) {
                    Text(sense.part + "  " + sense.meaning).font(.title3.bold()).foregroundStyle(.tint)
                        .accessibilityIdentifier("study.meaning")
                    WordDetails(term:sense.term,senses:session.dictionary.lookup(sense.term))
                }.cardSurface()
                if lesson.format == .introduction {
                    Text("这次是新学自评，不计入独立答对。").font(.footnote).foregroundStyle(Ink.secondaryText)
                    HStack(spacing:8) {
                        ForEach(Rating.allCases,id:\.self) { rating in
                            Button { answer(.rating(rating)) } label: {
                                Text(rating.title).font(.subheadline.bold()).frame(maxWidth:.infinity,minHeight:48)
                                    .foregroundStyle(rating == .known ? Ink.actionText : Ink.bodyText)
                                    .background(rating == .known ? Color.accentColor : Color.accentColor.opacity(0.1),
                                                in:RoundedRectangle(cornerRadius:13))
                            }.accessibilityIdentifier("rate." + rating.rawValue)
                        }
                    }
                } else {
                    HStack {
                        Button("没想起") { answer(.recall(false)) }.buttonStyle(.bordered)
                            .accessibilityIdentifier("recall.miss")
                        Button("记得") { answer(.recall(true)) }.buttonStyle(.borderedProminent).foregroundStyle(Ink.actionText)
                            .accessibilityIdentifier("recall.know")
                    }.controlSize(.large)
                }
                if item.source != nil { originButton }
            } else {
                Text(lesson.format == .introduction ? "先想一想它的意思，再翻卡自评。" : "先尝试回忆，再揭晓核对。")
                    .font(.subheadline).foregroundStyle(Ink.secondaryText)
                Button("揭晓释义") { help() }.buttonStyle(StudyButton()).accessibilityIdentifier("study.reveal")
            }
        case .spelling: EmptyView()
        }
    }

    private var spellingTask: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("写出对应的英文表达").font(.title2.bold())
            Text(sense.part + "  " + lesson.spellingMeaning).font(.title3.bold()).cardSurface()
            if let prompt = lesson.spellingPrompt {
                Text(prompt).font(.system(.title3,design:.serif)).lineSpacing(4)
                    .accessibilityIdentifier("spell.prompt")
            } else if let guide = lesson.spellingGuide(in:session.dictionary) {
                Text(guide).font(.subheadline).foregroundStyle(Ink.secondaryText)
                    .accessibilityIdentifier("spell.guide")
            }
            TextField("输入拼写",text:$spelling)
                .textInputAutocapitalization(.never).autocorrectionDisabled().focused($typing)
                .submitLabel(.done).onSubmit { if !Reading.normalize(spelling).isEmpty { answer(.spelling(spelling)) } }
                .padding().background(Ink.surface,in:RoundedRectangle(cornerRadius:13))
                .accessibilityIdentifier("spell.input")
            Button("提交拼写") { answer(.spelling(spelling)) }.buttonStyle(StudyButton())
                .disabled(Reading.normalize(spelling).isEmpty).accessibilityIdentifier("spell.submit")
            assistance
            Text("按词卡拼写核对，忽略大小写与多余空格。其他近义表达不在本题评分范围。")
                .font(.footnote).foregroundStyle(Ink.secondaryText)
        }
    }

    @ViewBuilder private var assistance: some View {
        if lesson.hinted {
            Label(lesson.hint,systemImage:"lightbulb.fill").font(.headline).foregroundStyle(.tint)
                .accessibilityIdentifier("study.hintText")
        } else {
            Button(lesson.drill == nil ? "查看提示 · 次日再练" : "查看提示") { help() }
                .font(.subheadline.bold()).accessibilityIdentifier("study.hint")
        }
        Button("不会，查看答案") { answer(.giveUp) }
            .font(.subheadline.bold()).frame(minHeight:44)
            .accessibilityHint(lesson.drill == nil ? "记录未掌握，明天再练" : "仅记录本次加练未掌握")
            .accessibilityIdentifier("study.giveUp")
    }

    private var originButton: some View {
        Button { original = true } label: { Label("回看原文",systemImage:"arrow.uturn.backward") }
            .accessibilityIdentifier("quiz.origin")
    }

    private func feedback(_ result: StudyResult) -> some View {
        let attempt = result.attempt
        let status = attempt?.title ?? (result.gaveUp == true ? "未掌握" : (result.success ? "加练通过" : "再巩固一下"))
        let pass = !(attempt?.weak ?? !result.success)
        let canContinue = (lesson.drill == nil || retry)
            ? !session.book.agenda(using:session.dictionary.catalog,on:Date()).queue.isEmpty
            : !tail.isEmpty
        let nextBatch = tail.isEmpty && batch?.hasNext == true
        return VStack(alignment:.leading,spacing:14) {
            Label(status,systemImage:pass ? "checkmark.circle.fill" : "arrow.clockwise.circle")
                .font(.title3.bold()).foregroundStyle(pass ? Color.accentColor : Ink.attention)
                .accessibilityIdentifier("quiz.result")
            if let picked = result.picked, !result.success {
                Text((lesson.format == .spelling ? "你的拼写 · " : "你选择了 ") + picked)
                    .foregroundStyle(Ink.secondaryText).accessibilityIdentifier("quiz.picked")
            }
            Text((item.source == nil ? "词书释义 · " : "收藏时的含义 · ") + sense.meaning)
                .font(.headline).accessibilityIdentifier("quiz.meaning")
            if let attempt {
                Text("下次复习  " + attempt.next.formatted(.dateTime.month().day()))
                    .font(.subheadline).foregroundStyle(Ink.secondaryText)
            } else {
                Text("加练已记录，正式首答和复习日期不变。").font(.subheadline).foregroundStyle(Ink.secondaryText)
            }
            HStack(spacing:16) {
                if item.source != nil { originButton }
                Spacer()
                if attempt?.weak == true {
                    Button("再练一次") { startRetry() }.buttonStyle(.bordered).accessibilityIdentifier("study.retry")
                }
            }
            Button(nextBatch ? "继续下一批" : (canContinue ? "下一项" : "返回今日学习")) {
                if canContinue || nextBatch { next() } else { dismiss() }
            }.buttonStyle(StudyButton()).accessibilityIdentifier("study.nextCard")
        }.cardSurface()
    }

    private func help() {
        do { lesson = try session.change { try $0.help(lesson,on:Date()) } }
        catch { self.error = error.localizedDescription }
    }

    private func answer(_ value: Response) {
        guard result == nil else { return }
        typing = false
        do { result = try session.change { try $0.finish(value,lesson:lesson,on:Date()) } }
        catch { self.error = error.localizedDescription }
    }

    private func move(_ next: Lesson) {
        speaker.stopSpeaking(at:.immediate)
        lesson = next
        spelling = ""
        result = nil
    }

    private func continuationDate() -> Date? {
        let date = Date()
        guard Calendar.current.isDate(lesson.date,inSameDayAs:date) else {
            error = PlanError.changed.localizedDescription
            return nil
        }
        return date
    }

    private func startRetry() {
        guard result?.attempt?.weak == true, let date = continuationDate() else { return }
        let kind: Drill = lesson.format == .spelling ? .spelling : .weak
        let reading = session.dictionary
        do {
            let next = try session.change { $0.practice(item,kind:kind,using:reading,on:date) }
            retry = true
            move(next)
        } catch { self.error = error.localizedDescription }
    }

    private func next() {
        guard result != nil, let date = continuationDate() else { return }
        let reading = session.dictionary
        if let drill = lesson.drill, !retry {
            if tail.isEmpty, let current = batch, current.hasNext {
                let next = session.book.practiceBatch(drill,using:reading,on:date,page:current.page + 1)
                guard !next.items.isEmpty else { error = PlanError.changed.localizedDescription; return }
                batch = next
                tail = next.items
            }
            guard !tail.isEmpty else { dismiss(); return }
            do {
                let next = try session.change { $0.practice(tail[0],kind:drill,using:reading,on:date) }
                tail.removeFirst()
                move(next)
            } catch { self.error = error.localizedDescription }
        } else {
            do {
                let head = try session.change { try $0.begin(using:reading,on:date) }
                retry = false
                move(head)
            } catch { self.error = error.localizedDescription }
        }
    }

    private func speak() {
        speaker.stopSpeaking(at:.immediate)
        let utterance = AVSpeechUtterance(string:sense.term)
        utterance.voice = AVSpeechSynthesisVoice(language:"en-US")
        utterance.rate = 0.43
        speaker.speak(utterance)
    }
}
