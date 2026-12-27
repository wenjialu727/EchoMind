import SwiftUI
import EchoCore

struct ReviewView: View {
    @EnvironmentObject private var session: StudySession
    @Environment(\.scenePhase) private var phase
    @State private var now = Date()
    @State private var round: StudyRound?
    @State private var batchMenu: BatchMenu?
    @State private var selection: (drill: Drill, page: Int)?
    @State private var settings = false
    @State private var catalogue = false
    @State private var error: String?
    @State private var showRecord: RevisionFocus?

    private struct RevisionFocus: Identifiable {
        let revision: Revision
        let source: SourceAnchor
        var id: SourceAnchor { source }
    }

    private struct BatchMenu: Identifiable {
        let drill: Drill
        let first: PracticeBatch
        var id: Drill { drill }
    }

    var body: some View {
        let book = session.book
        let agenda = book.agenda(using:session.dictionary.catalog,on:now)
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    DailyHeader(agenda:agenda,plan:book.plan)
                    if !agenda.queue.isEmpty {
                        Button { start() } label: {
                            Label(agenda.resumed ? "继续上次学习" : (agenda.due.isEmpty ? "开始新学" : "开始复习"),
                                  systemImage:"play.fill")
                        }.buttonStyle(StudyButton()).accessibilityIdentifier("review.start")
                    } else if agenda.today.isEmpty && book.plan == nil && book.cards.isEmpty {
                        Button { session.tab = .read } label: {
                            Label("去阅读，收藏第一个词义",systemImage:"book.fill")
                        }.buttonStyle(StudyButton()).accessibilityIdentifier("review.read")
                    }
                    if let plan = book.plan {
                        progress(plan,agenda)
                    } else {
                        Button { settings = true } label: {
                            HStack(spacing:13) {
                                Image(systemName:"books.vertical.fill").font(.title).foregroundStyle(.tint)
                                VStack(alignment:.leading,spacing:5) {
                                    Text("制定考试学习计划").font(.headline)
                                    Text("从四级或六级词书出发，搭配自己的生词。").font(.subheadline)
                                        .foregroundStyle(Ink.secondaryText).fixedSize(horizontal:false,vertical:true)
                                }
                                Spacer()
                                Image(systemName:"chevron.right").foregroundStyle(Ink.secondaryText)
                            }.cardSurface()
                        }.buttonStyle(.plain).accessibilityIdentifier("plan.create")
                    }
                    if agenda.canSpell {
                        practice(agenda)
                    }
                    if !agenda.today.isEmpty { records(agenda) }
                    if !agenda.weak.isEmpty { weaknesses(agenda) }
                }.padding(.horizontal,18).padding(.vertical,12)
            }
            .background(Ink.canvas)
            .navigationTitle("今日学习").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.topBarLeading) {
                    Button("词书") { catalogue = true }.accessibilityIdentifier("library.open")
                }
                ToolbarItem(placement:.topBarTrailing) {
                    Button("计划") { settings = true }.accessibilityIdentifier("plan.open")
                }
            }
            .onAppear { now = Date() }
            .onChange(of:phase) { _, value in if value == .active { now = Date() } }
            .onReceive(NotificationCenter.default.publisher(for:.NSCalendarDayChanged)) { _ in now = Date() }
            .sheet(isPresented:$settings) { PlanEditor(initial:session.book.plan) }
            .sheet(isPresented:$catalogue) { BookBrowser(initial:session.book.plan?.book ?? .basic) }
            .sheet(item:$showRecord) { item in OriginalView(revision:item.revision,focus:item.source) }
            .sheet(item:$batchMenu,onDismiss:openSelection) { menu in batchPicker(menu) }
            .fullScreenCover(item:$round,onDismiss:{ now = Date() }) { data in StudyPlayer(round:data) }
            .problem($error)
        }
    }

    private func progress(_ plan: StudyPlan, _ agenda: Agenda) -> some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Image(systemName:plan.mode == .personal ? "bookmark.fill" : "books.vertical.fill").foregroundStyle(.tint)
                Text(plan.mode == .personal ? "我的生词本" : plan.book.title).font(.headline)
                Spacer()
            }
            if agenda.total > 0 {
                ProgressView(value:Double(agenda.covered),total:Double(agenda.total))
                Text("已接触 \(agenda.covered) / \(agenda.total) 个词头")
                    .font(.caption).foregroundStyle(Ink.secondaryText).accessibilityIdentifier("study.coverage")
            }
            Text(plan.limit == 0 ? "已暂停新学，保留所有到期复习" :
                    "每日新学上限 \(plan.limit) 项" + (plan.mode == .mixed ? " · 个人优先 \(plan.preferred) 项" : ""))
                .font(.subheadline)
            if let preview = agenda.nextPreview {
                Label(preview,systemImage:"arrow.right.circle")
                    .lineLimit(2).font(.footnote).foregroundStyle(Ink.secondaryText).accessibilityIdentifier("study.next")
            }
        }.cardSurface()
    }

    private func practice(_ agenda: Agenda) -> some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("自由加练").font(.title3.bold())
                Spacer()
                Text("今日 \(agenda.practiced) 次").font(.caption).foregroundStyle(Ink.secondaryText)
                    .accessibilityIdentifier("drill.count")
            }
            ViewThatFits(in:.horizontal) {
                HStack(spacing:8) {
                    drillButton(.weak,"arrow.clockwise",enabled:!agenda.weak.isEmpty)
                    drillButton(.today,"rectangle.stack",enabled:agenda.canRecap)
                    drillButton(.spelling,"keyboard",enabled:true)
                }
                VStack(spacing:8) {
                drillButton(.weak,"arrow.clockwise",enabled:!agenda.weak.isEmpty)
                drillButton(.today,"rectangle.stack",enabled:agenda.canRecap)
                drillButton(.spelling,"keyboard",enabled:true)
                }
            }
            Text("加练不改已完成的首答和日期。今天看过答案的待答题不计独立答对。今日待巩固项中，\(agenda.corrected) 项已在加练中通过（含提示）。")
                .font(.caption).foregroundStyle(Ink.secondaryText)
        }
    }

    private func drillButton(_ kind: Drill,_ symbol: String,enabled: Bool) -> some View {
        Button { start(kind) } label: {
            VStack(spacing:7) {
                Image(systemName:symbol).font(.title3)
                Text(kind.title).font(.footnote.bold()).fixedSize()
            }.frame(maxWidth:.infinity).padding(.vertical,13)
                .background(Ink.surface,in:RoundedRectangle(cornerRadius:15))
        }.disabled(!enabled).accessibilityIdentifier("drill." + kind.rawValue)
    }

    private func records(_ agenda: Agenda) -> some View {
        let answered = agenda.today
        let assisted = answered.filter { $0.success && $0.detail?.assisted == true }.count
        return LazyVStack(alignment:.leading,spacing:12) {
            Text("今天的记录").font(.title3.bold())
            Text("独立答对 \(answered.filter(\.independent).count) 项 · 待巩固 \(answered.filter(\.weak).count) 项")
                .font(.footnote).foregroundStyle(Ink.secondaryText)
            if assisted > 0 {
                Text("其中 \(assisted) 项看过提示或答案后答对，仍计入待巩固。")
                    .font(.footnote).foregroundStyle(Ink.secondaryText)
            }
            ForEach(answered.reversed()) { row in
                let term = row.detail?.sense.term ?? row.source?.selected ?? "历史词义"
                let hidden = agenda.hidesForSpelling(term)
                HStack(spacing:10) {
                    VStack(alignment:.leading,spacing:5) {
                        Text(hidden ? "还有同词拼写待答" : term)
                            .font(.system(.headline,design:.serif))
                        if !hidden, let meaning = row.detail?.sense.meaning {
                            Text(meaning).lineLimit(2).font(.subheadline)
                        }
                        Text("下次 \(row.next.formatted(.dateTime.month().day()))").font(.caption).foregroundStyle(Ink.secondaryText)
                    }
                    Spacer()
                    Text((row.isNew ? "新学 · " : "") + row.title).font(.subheadline.bold())
                        .foregroundStyle(row.weak ? Ink.attention : Color.accentColor)
                    if !hidden, let source = row.source, let version = session.book.revision(source.revision) {
                        Button { showRecord = RevisionFocus(revision:version,source:source) } label: {
                            Image(systemName:"arrow.uturn.backward").frame(width:30,height:38)
                        }.accessibilityLabel("回看原句")
                    }
                }.cardSurface()
            }
        }
    }

    private func weaknesses(_ agenda: Agenda) -> some View {
        let visible = agenda.weak.filter { !agenda.hidesForSpelling($0.sense.term) }
        return LazyVStack(alignment:.leading,spacing:10) {
            Text("待巩固 · \(agenda.weak.count)").font(.title3.bold())
            if visible.count < agenda.weak.count {
                Text("其中 \(agenda.weak.count - visible.count) 项有拼写待答，提交后再显示词卡。")
                    .font(.footnote).foregroundStyle(Ink.secondaryText)
            }
            ForEach(visible) { item in
                HStack {
                    Text(item.sense.term).font(.system(.headline,design:.serif))
                    Text(item.sense.meaning).font(.subheadline).lineLimit(2)
                    Spacer()
                    Button("重练") { start(.weak,only:item) }.font(.subheadline.bold())
                }.cardSurface()
            }
        }
    }

    private func batchPicker(_ menu: BatchMenu) -> some View {
        NavigationStack {
            List(0..<menu.first.pageCount,id:\.self) { page in
                Button {
                    selection = (menu.drill,page)
                    batchMenu = nil
                } label: {
                    HStack {
                        Text("第 \(menu.first.rangeLabel(for:page)) 项")
                        Spacer()
                        Image(systemName:"chevron.right").foregroundStyle(Ink.secondaryText)
                    }.frame(minHeight:44).contentShape(Rectangle())
                }.accessibilityIdentifier("batch.\(page)")
            }
            .navigationTitle("\(menu.drill.title) · 选批次")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) {
                Button("取消") { batchMenu = nil }
            } }
        }.presentationDetents([.medium,.large])
    }

    private func openSelection() {
        guard let selected = selection else { return }
        selection = nil
        start(selected.drill,page:selected.page)
    }

    private func start(_ drill: Drill? = nil, only item: StudyItem? = nil, page: Int? = nil) {
        guard round == nil else { return }
        do {
            let dictionary = session.dictionary
            let date = Date()
            if let drill {
                if let item {
                    let pool = session.book.practiceItems(drill,using:dictionary,on:date)
                    guard let active = pool.first(where:{ $0.id == item.id }) else { throw PlanError.changed }
                    let lesson = try session.change { $0.practice(active,kind:drill,using:dictionary,on:date) }
                    round = StudyRound(first:lesson)
                    return
                }
                let batch = session.book.practiceBatch(drill,using:dictionary,on:date,page:page ?? 0)
                if page == nil && batch.pageCount > 1 {
                    batchMenu = BatchMenu(drill:drill,first:batch)
                    return
                }
                guard let first = batch.items.first else { throw PlanError.empty }
                let lesson = try session.change { $0.practice(first,kind:drill,using:dictionary,on:date) }
                round = StudyRound(first:lesson,batch:batch)
            } else {
                let lesson = try session.change { try $0.begin(using:dictionary,on:date) }
                round = StudyRound(first:lesson)
            }
        } catch { self.error = error.localizedDescription; now = Date() }
    }
}

private struct DailyHeader: View {
    let agenda: Agenda
    let plan: StudyPlan?

    private var headline: String {
        if !agenda.queue.isEmpty {
            return plan == nil ? "待复习 \(agenda.due.count) 项" : "剩余 \(agenda.queue.count) 项"
        }
        return agenda.today.isEmpty ? "暂无待学" : "今日已完成"
    }

    var body: some View {
        let total = agenda.today.count + agenda.queue.count
        let fraction = Double(agenda.today.count) / Double(max(total,1))
        VStack(alignment:.leading,spacing:18) {
            HStack {
                VStack(alignment:.leading,spacing:7) {
                    Text(plan?.mode.title ?? "个人复习").font(.subheadline.bold()).foregroundStyle(Ink.sand)
                    Text(headline)
                        .font(.system(.title,design:.rounded,weight:.bold)).minimumScaleFactor(0.82)
                        .accessibilityLabel(agenda.queue.isEmpty ? headline + "，剩余 0 项" : headline)
                        .accessibilityIdentifier("review.count")
                }
                Spacer()
                if total > 0 {
                    ZStack {
                        Circle().fill(Ink.navy)
                        Circle().stroke(.white.opacity(0.42),lineWidth:6)
                        Circle().trim(from:0,to:CGFloat(fraction))
                            .stroke(Ink.sand,style:StrokeStyle(lineWidth:6,lineCap:.round)).rotationEffect(.degrees(-90))
                        Text("\(Int(fraction*100))%").font(.system(.subheadline,design:.rounded,weight:.bold))
                            .lineLimit(1).minimumScaleFactor(0.5).padding(6)
                    }.frame(width:68,height:68).accessibilityLabel("今日完成百分之\(Int(fraction*100))")
                } else {
                    Image(systemName:"books.vertical").font(.largeTitle).foregroundStyle(Ink.sand)
                }
            }
            if total == 0 {
                Text(plan?.limit == 0 ? "新学已暂停，到期后可继续复习。" : "收藏原句中的词义，或从考试词书开始。")
                    .font(.subheadline).fixedSize(horizontal:false,vertical:true)
            } else {
                HStack(spacing:10) {
                    if plan != nil { value("待新学",agenda.fresh.count) }
                    value("待复习",agenda.due.count)
                    value("已完成",agenda.today.count)
                }
            }
        }.padding(20).foregroundStyle(.white)
            .background { Landscape(travel:false).overlay(Ink.navy.opacity(0.52)).accessibilityHidden(true) }
            .clipShape(RoundedRectangle(cornerRadius:22))
    }

    private func value(_ title: String,_ n: Int) -> some View {
        VStack(alignment:.leading,spacing:3) {
            Text("\(n)").font(.system(.title3,design:.rounded,weight:.bold))
            Text(title).font(.caption)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
