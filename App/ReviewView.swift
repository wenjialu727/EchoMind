import SwiftUI
import EchoCore

struct ReviewView: View {
    @EnvironmentObject private var session: StudySession
    @Environment(\.scenePhase) private var phase
    @State private var now = Date()
    @State private var round: StudyRound?
    @State private var settings = false
    @State private var catalogue = false
    @State private var error: String?
    @State private var showRecord: RevisionFocus?

    private struct RevisionFocus: Identifiable {
        let revision: Revision
        let source: SourceAnchor
        var id: SourceAnchor { source }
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
            if let item = agenda.queue.first {
                Label("下一项 · \(item.sense.term) · \(item.label)",systemImage:"arrow.right.circle")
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
            Text("加练不改变首答和复习日期。今天已订正 \(agenda.corrected) 项。")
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
        return LazyVStack(alignment:.leading,spacing:12) {
            Text("今天的记录").font(.title3.bold())
            Text("独立答对 \(answered.filter(\.independent).count) · 提示后答对 \(answered.filter { $0.success && $0.detail?.hinted == true }.count) · 待巩固 \(answered.filter(\.weak).count)")
                .font(.footnote).foregroundStyle(Ink.secondaryText)
            ForEach(answered.reversed()) { row in
                HStack(spacing:10) {
                    VStack(alignment:.leading,spacing:5) {
                        Text(row.detail?.sense.term ?? row.source?.selected ?? "历史词义")
                            .font(.system(.headline,design:.serif))
                        if let meaning = row.detail?.sense.meaning {
                            Text(meaning).lineLimit(2).font(.subheadline)
                        }
                        Text("下次 \(row.next.formatted(.dateTime.month().day()))").font(.caption).foregroundStyle(Ink.secondaryText)
                    }
                    Spacer()
                    Text((row.isNew ? "新学 · " : "") + row.title).font(.subheadline.bold())
                        .foregroundStyle(row.weak ? Ink.attention : Color.accentColor)
                    if let source = row.source, let version = session.book.revision(source.revision) {
                        Button { showRecord = RevisionFocus(revision:version,source:source) } label: {
                            Image(systemName:"arrow.uturn.backward").frame(width:30,height:38)
                        }.accessibilityLabel("回看原句")
                    }
                }.cardSurface()
            }
        }
    }

    private func weaknesses(_ agenda: Agenda) -> some View {
        LazyVStack(alignment:.leading,spacing:10) {
            Text("待巩固 · \(agenda.weak.count)").font(.title3.bold())
            ForEach(agenda.weak) { item in
                HStack {
                    Text(item.sense.term).font(.system(.headline,design:.serif))
                    Text(item.sense.meaning).font(.subheadline).lineLimit(2)
                    Spacer()
                    Button("重练") { start(.weak,only:item) }.font(.subheadline.bold())
                }.cardSurface()
            }
        }
    }

    private func start(_ drill: Drill? = nil, only item: StudyItem? = nil) {
        guard round == nil else { return }
        do {
            let dictionary = session.dictionary
            let date = Date()
            if let drill {
                let available = session.book.practiceItems(drill,using:dictionary,on:date)
                let items = item == nil ? Array(available.prefix(30)) : available.filter { $0.id == item?.id }
                guard let first = items.first else { throw PlanError.empty }
                round = StudyRound(first:session.book.practice(first,kind:drill,using:dictionary,on:date),
                                   tail:Array(items.dropFirst()))
            } else {
                let lesson = try session.change { try $0.begin(using:dictionary,on:date) }
                round = StudyRound(first:lesson,tail:[])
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
