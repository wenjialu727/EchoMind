import SwiftUI
import EchoCore

struct ReviewView: View {
    @EnvironmentObject private var session: StudySession
    @Environment(\.scenePhase) private var phase
    @State private var now = Date()
    @State private var question: Question?
    @State private var error: String?

    var body: some View {
        let queue = session.book.due(on:now)
        let answered = session.book.attempts.filter { Calendar.current.isDate($0.date,inSameDayAs:now) }
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:21) {
                    VStack(alignment:.leading,spacing:10) {
                        Text("DAILY  /  REVIEW").tracking(1.6).font(.caption.bold()).foregroundStyle(Ink.mint)
                        Text("待复习 \(queue.count) 项").font(.title.bold()).accessibilityIdentifier("review.count")
                        Text("今日已完成 \(answered.count) 项").font(.subheadline)
                    }.padding(22).foregroundStyle(.white).frame(maxWidth:.infinity,minHeight:158,alignment:.leading)
                        .background { Landscape().accessibilityHidden(true) }.clipShape(RoundedRectangle(cornerRadius:22))
                    if let first = queue.first {
                        VStack(alignment:.leading,spacing:12) {
                            Label("回到你的原句",systemImage:"text.quote").font(.headline)
                            Text("按收藏时确认的含义作答。缺少可靠选项时，先回忆，再揭晓。每个词义每天只记录一次。")
                                .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        }.cardSurface()
                        Button("开始复习") {
                            do {
                                question = try session.book.question(for:first.id,using:session.dictionary,on:Date())
                            } catch { self.error = error.localizedDescription; now = Date() }
                        }.buttonStyle(StudyButton()).accessibilityIdentifier("review.start")
                    } else if session.book.marks.isEmpty {
                        ContentUnavailableView("暂无复习内容",systemImage:"bookmark",description:Text("先到阅读材料中收藏一个词义。"))
                    } else {
                        Label("今天的任务已完成",systemImage:"checkmark.circle.fill")
                            .font(.headline).foregroundStyle(.tint).cardSurface()
                    }
                    if !answered.isEmpty {
                        Text("今天的记录").font(.title3.bold())
                        ForEach(answered.reversed()) { row in
                            HStack {
                                VStack(alignment:.leading,spacing:5) {
                                    Text(row.source.selected).font(.system(.headline,design:.serif))
                                    Text("下次 \(row.next.formatted(.dateTime.month().day()))").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(row.choice == nil ? (row.success ? "自评记得" : "自评待巩固") :
                                    (row.success ? "答对" : "待巩固")).font(.subheadline.bold())
                            }.cardSurface()
                        }
                    }
                }.padding(18)
            }
            .background(Color(uiColor:.systemGroupedBackground))
            .navigationTitle("原句复习")
            .onAppear { now = Date() }
            .onChange(of:phase) { _, newPhase in if newPhase == .active { now = Date() } }
            .onReceive(NotificationCenter.default.publisher(for:.NSCalendarDayChanged)) { _ in now = Date() }
            .fullScreenCover(item:$question,onDismiss:{ now = Date() }) { q in
                QuizView(question:q)
            }.problem($error)
        }
    }
}

private struct QuizView: View {
    let question: Question
    @EnvironmentObject private var session: StudySession
    @Environment(\.dismiss) private var dismiss
    @State private var revealed = false
    @State private var result: Attempt?
    @State private var error: String?
    @State private var original = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:19) {
                    Text(question.recall ? "回忆高亮表达的含义" : "这里的 \(question.mark.source.selected) 是什么意思？")
                        .font(.title2.bold())
                    Highlight(source:question.mark.source).cardSurface()
                    if let result {
                        feedback(result)
                    } else if question.recall {
                        if revealed {
                            Text(question.mark.sense.meaning).font(.title3.bold()).cardSurface()
                            HStack {
                                Button("没想起") { answer(.recall(false)) }.buttonStyle(.bordered)
                                Button("记得") { answer(.recall(true)) }.buttonStyle(.borderedProminent)
                            }.controlSize(.large)
                        } else {
                            Button("揭晓本句义") { revealed = true }.buttonStyle(StudyButton())
                        }
                    } else {
                        ForEach(Array(question.choices.enumerated()),id:\.element.id) { n, option in
                            Button { answer(.choice(option.id)) } label: {
                                HStack(spacing:14) {
                                    Text("\(n+1)").font(.headline).foregroundStyle(.tint)
                                    Text(option.meaning).font(.headline)
                                    Spacer()
                                }.cardSurface()
                            }.buttonStyle(.plain).accessibilityIdentifier("choice." + option.id)
                        }
                    }
                }.padding(19)
            }
            .background(Color(uiColor:.systemGroupedBackground))
            .navigationTitle(question.recall ? "主动回忆" : "原句辨义").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) {
                Button(result == nil ? "退出" : "完成") { dismiss() }.accessibilityIdentifier("quiz.done")
            } }
            .sheet(isPresented:$original) {
                if let v = session.book.revision(question.mark.source.revision) {
                    OriginalView(revision:v,focus:question.mark.source)
                }
            }.problem($error)
        }
    }

    private func feedback(_ attempt: Attempt) -> some View {
        VStack(alignment:.leading,spacing:16) {
            Label(question.recall ? (attempt.success ? "已记住" : "继续巩固") : (attempt.success ? "答对了" : "再看一遍"),
                  systemImage:attempt.success ? "checkmark.circle.fill" : "arrow.clockwise.circle")
                .font(.title3.bold()).foregroundStyle(.tint).accessibilityIdentifier("quiz.result")
            if let picked = question.choices.first(where: { $0.id == attempt.choice }), !attempt.success {
                Text("你选择了 \(picked.meaning)").foregroundStyle(.secondary).accessibilityIdentifier("quiz.picked")
            }
            Text("收藏时的含义 · \(question.mark.sense.meaning)").font(.headline).accessibilityIdentifier("quiz.meaning")
            Text("下次复习  \(attempt.next.formatted(.dateTime.month().day()))").font(.subheadline).foregroundStyle(.secondary)
            Button("回看原文") { original = true }.accessibilityIdentifier("quiz.origin")
            Button("返回复习") { dismiss() }.buttonStyle(StudyButton())
        }.cardSurface()
    }

    private func answer(_ value: Answer) {
        guard result == nil else { return }
        do { result = try session.change { try $0.submit(value,for:question,on:Date()) } }
        catch { self.error = error.localizedDescription }
    }
}
