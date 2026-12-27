import SwiftUI
import EchoCore

struct PlanEditor: View {
    @EnvironmentObject private var session: StudySession
    @Environment(\.dismiss) private var dismiss
    @State private var plan: StudyPlan
    @State private var error: String?
    @State private var previousLimit: Int
    @State private var previousSlots: Int

    init(initial: StudyPlan?) {
        let saved = initial ?? StudyPlan()
        _plan = State(initialValue:saved)
        _previousLimit = State(initialValue:saved.limit == 0 ? 10 : saved.limit)
        _previousSlots = State(initialValue:saved.limit == 0 ? 3 : saved.preferred)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    Text("学习来源").font(.title3.bold())
                    Picker("学习来源",selection:$plan.mode) {
                        ForEach(PlanMode.allCases,id:\.self) { mode in Text(mode.title).tag(mode) }
                    }.pickerStyle(.segmented)
                    if plan.mode != .personal { books }
                    quota
                    rhythm
                    if session.book.plan != nil {
                        Button("停用计划，返回个人复习") { save(nil) }
                            .font(.subheadline).frame(maxWidth:.infinity)
                        Text("停用或换书都会保留作答记录。重新启用后按原定日期继续复习。")
                            .font(.footnote).foregroundStyle(Ink.secondaryText)
                    }
                }.padding(18)
            }.background(Ink.canvas)
                .navigationTitle("学习计划").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement:.confirmationAction) {
                        Button("保存") { save(plan) }.accessibilityIdentifier("plan.save")
                    }
                }
                .problem($error)
        }
    }

    private var books: some View {
        VStack(spacing:14) {
            ForEach(ExamBook.allCases,id:\.self) { book in
                Button { plan.book = book } label: {
                    HStack(spacing:13) {
                        Image(systemName:plan.book == book ? "checkmark.circle.fill" : "circle")
                            .font(.title2).foregroundStyle(.tint)
                        VStack(alignment:.leading,spacing:3) {
                            Text(book.title).font(.headline)
                            Text(book.label).font(.caption).foregroundStyle(Ink.secondaryText)
                        }
                        Spacer()
                        Text("\(session.dictionary.catalog.count(book)) 词").font(.subheadline.monospacedDigit())
                            .foregroundStyle(Ink.secondaryText)
                    }.frame(minHeight:40).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("plan." + book.rawValue)
            }
            Text("按 ECDICT 标签筛选。六级增补去除四级已收词，综合词书合并两组。")
                .font(.caption).foregroundStyle(Ink.secondaryText).frame(maxWidth:.infinity,alignment:.leading)
        }.cardSurface()
    }

    private var quota: some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Text("每日新学").font(.headline)
                Spacer()
                Text("\(plan.limit) 项").font(.headline.monospacedDigit()).foregroundStyle(.tint)
                    .accessibilityIdentifier("plan.limit")
            }
            if plan.limit > 0 {
                HStack(spacing:8) {
                    ForEach([5,10,20,30],id:\.self) { number in
                        Button { setLimit(number) } label: {
                            Text("\(number)").font(.subheadline.bold()).frame(maxWidth:.infinity,minHeight:38)
                                .foregroundStyle(plan.limit == number ? Ink.actionText : Ink.bodyText)
                                .background(plan.limit == number ? Color.accentColor : Color.accentColor.opacity(0.1),
                                            in:RoundedRectangle(cornerRadius:12))
                        }.accessibilityIdentifier("limit.\(number)")
                    }
                }
                Stepper("自定数量",value:Binding(get:{plan.limit},set:setLimit),in:1...100)
                if plan.mode == .mixed {
                    Stepper("个人优先 \(plan.preferred) 项",value:$plan.preferred,in:0...plan.limit)
                }
            }
            Toggle("只复习，暂停新学",isOn:Binding(get:{plan.limit == 0},set:{ pause in
                if pause {
                    previousLimit = plan.limit
                    previousSlots = plan.preferred
                    setLimit(0)
                } else {
                    setLimit(previousLimit)
                    plan.preferred = min(previousSlots,plan.limit)
                }
            })).accessibilityIdentifier("plan.reviewOnly")
            Text("先完成到期复习，再使用新学名额。混合模式下名额互补，同一词义只安排一次。")
                .font(.footnote).foregroundStyle(Ink.secondaryText)
        }.cardSurface()
    }

    private var rhythm: some View {
        VStack(alignment:.leading,spacing:13) {
            Text("复习节奏").font(.headline)
            Picker("复习节奏",selection:$plan.pace) {
                ForEach(Pace.allCases,id:\.self) { pace in Text(pace.title).tag(pace) }
            }.pickerStyle(.segmented)
            Text(plan.pace.days.map { String($0) }.joined(separator:" → ") + " 天")
                .font(.subheadline.bold()).foregroundStyle(.tint)
            Text("这是连续通过后的间隔。答错或使用提示会回到第一级，次日重练。调整节奏只影响之后的作答。")
                .font(.footnote).foregroundStyle(Ink.secondaryText)
            Divider()
            Toggle("正式复习使用拼写题",isOn:$plan.spelling)
            Text("关闭时优先用确认过的原句辨义。缺少可靠选项时先回忆再自评。")
                .font(.footnote).foregroundStyle(Ink.secondaryText)
        }.cardSurface()
    }

    private func setLimit(_ number: Int) {
        plan.limit = number
        plan.preferred = min(plan.preferred,number)
    }

    private func save(_ value: StudyPlan?) {
        let catalog = session.dictionary.catalog
        do {
            try session.change { try $0.configure(value,using:catalog) }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

struct BookBrowser: View {
    @EnvironmentObject private var session: StudySession
    @Environment(\.dismiss) private var dismiss
    @State private var selected: ExamBook
    @State private var filter = 0
    @State private var search = ""
    @State private var detail: Sense?
    @State private var editing = false

    init(initial: ExamBook) { _selected = State(initialValue:initial) }

    var body: some View {
        let entries = session.dictionary.catalog.entries(selected)
        let learned = session.book.historyBySense
        let paused = session.book.study?.paused ?? []
        let count = entries.filter { learned[$0.id] != nil }.count
        let shown = entries.filter { sense in
            let include = filter == 0 || (filter == 1 && learned[sense.id] == nil && !paused.contains(sense.id))
                || (filter == 2 && learned[sense.id] != nil) || (filter == 3 && paused.contains(sense.id))
            return include && (search.isEmpty || sense.term.localizedCaseInsensitiveContains(search)
                               || sense.meaning.localizedCaseInsensitiveContains(search))
        }
        NavigationStack {
            VStack(alignment:.leading,spacing:10) {
                Picker("词书",selection:$selected) {
                    ForEach(ExamBook.allCases,id:\.self) { item in Text(item.title).tag(item) }
                }.pickerStyle(.segmented)
                HStack {
                    Text("已接触 \(count) / \(entries.count) 词").font(.headline).accessibilityIdentifier("library.count")
                    Spacer()
                    Button("用这本制定计划") { editing = true }.font(.subheadline.bold())
                }
                ProgressView(value:Double(count),total:Double(max(entries.count,1)))
                Text("每个词头选一个义项起步。看过这个义项不代表掌握整词。")
                    .font(.caption).foregroundStyle(Ink.secondaryText)
                TextField("搜索单词或释义",text:$search).textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("library.search")
                Picker("学习状态",selection:$filter) {
                    Text("全部").tag(0)
                    Text("未学").tag(1)
                    Text("已接触").tag(2)
                    Text("暂停").tag(3)
                }.pickerStyle(.segmented)
                if shown.isEmpty {
                    ContentUnavailableView("没有匹配的词",systemImage:"text.magnifyingglass")
                } else {
                    List(shown) { sense in
                        Button { detail = sense } label: {
                            HStack {
                                VStack(alignment:.leading,spacing:4) {
                                    Text(sense.term).font(.system(.title3,design:.serif,weight:.semibold))
                                    Text(sense.part + "  " + sense.meaning).lineLimit(1).font(.subheadline)
                                        .foregroundStyle(Ink.secondaryText)
                                }
                                Spacer()
                                if paused.contains(sense.id) { Image(systemName:"pause.circle") }
                                else if learned[sense.id] != nil { Image(systemName:"checkmark.circle").foregroundStyle(.tint) }
                                Image(systemName:"chevron.right").font(.caption).foregroundStyle(Ink.secondaryText)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("browse." + sense.id)
                    }.listStyle(.plain)
                }
            }.padding(.horizontal,16).padding(.top,10)
                .navigationTitle("考试词书").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("library.done")
                } }
                .sheet(item:$detail) { sense in BookDetail(sense:sense) }
                .sheet(isPresented:$editing) {
                    PlanEditor(initial:proposed)
                }
        }
    }

    private var proposed: StudyPlan {
        var value = session.book.plan ?? StudyPlan()
        value.book = selected
        if value.mode == .personal { value.mode = .mixed }
        return value
    }
}

private struct BookDetail: View {
    let sense: Sense
    @EnvironmentObject private var session: StudySession
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?

    var body: some View {
        let paused = session.book.study?.paused.contains(sense.id) == true
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    Text(sense.term).font(.system(.largeTitle,design:.serif,weight:.bold))
                    DictionaryNote(term:sense.term)
                    Text(sense.part + "  " + sense.meaning).font(.headline).foregroundStyle(.tint)
                    if sense.clue.hasSuffix(".") { Text(sense.clue).font(.system(.title3,design:.serif)) }
                    WordDetails(term:sense.term,senses:session.dictionary.lookup(sense.term))
                    Divider()
                    if let row = session.book.historyBySense[sense.id] {
                        Text(row.title + " · 下次 " + row.next.formatted(.dateTime.month().day()))
                    } else { Text("还未正式学习") }
                    Text("暂停会让这个词义在所有计划中暂时退出队列，保留原有记录。")
                        .font(.footnote).foregroundStyle(Ink.secondaryText)
                    Button(paused ? "恢复学习" : "暂停此义项") {
                        do { try session.change { $0.pause(sense.id,paused:!paused) } }
                        catch { self.error = error.localizedDescription }
                    }.buttonStyle(StudyButton()).accessibilityIdentifier("book.pause")
                }.frame(maxWidth:.infinity,alignment:.leading).padding(20)
            }.navigationTitle("词书预览").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("book.done")
                } }.problem($error)
        }
    }
}
