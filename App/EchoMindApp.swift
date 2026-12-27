import SwiftUI
import EchoCore

@main
struct EchoMindApp: App {
    var body: some Scene { WindowGroup { ReaderRoot() } }
}

@MainActor
final class StudySession: ObservableObject {
    enum Tab: Hashable { case read, vocabulary, review }
    @Published var tab = Tab.read
    let sample: Reading
    let dictionary: Reading
    @Published private var file: NotebookFile
    var book: Notebook { file.book }

    func pictureURL(_ document: String) -> URL? {
        guard UUID(uuidString:document) != nil else { return nil }
        return file.url.deletingLastPathComponent().appendingPathComponent(document + ".image")
    }

    func audioURL(_ document: String, suffix: String) -> URL? {
        guard UUID(uuidString:document) != nil, AudioTrack.formats.contains(suffix) else { return nil }
        return file.url.deletingLastPathComponent().appendingPathComponent(document + "." + suffix)
    }

    func store(_ draft: ImportDraft, title: String, corrected: String) async throws -> Revision {
        _ = try TextImport.validate(corrected)
        let document = UUID().uuidString
        let url = draft.audio.map { audioURL(document,suffix:$0.track.suffix) } ?? pictureURL(document)
        let attachment = draft.photo ?? draft.audio?.bytes
        if let bytes = attachment {
            guard let url else { throw MediaError.invalid }
            try await Task.detached(priority:.userInitiated) {
                try bytes.write(to:url,options:[.atomic,.completeFileProtection])
            }.value
        }
        do {
            return try change {
                try $0.imported(title:title,raw:draft.raw.isEmpty ? corrected : draft.raw,
                                corrected:corrected,kind:draft.kind,document:document,media:draft.media)
            }
        } catch {
            if let url, attachment != nil { try? FileManager.default.removeItem(at:url) }
            throw error
        }
    }

    init(sample: Reading, dictionary: Reading, file: NotebookFile) {
        self.sample = sample
        self.dictionary = dictionary
        self.file = file
    }

    @discardableResult
    func change<T>(_ update: (inout Notebook) throws -> T) throws -> T {
        try file.update(update)
    }

    nonisolated static func load() throws -> (Reading, Reading, NotebookFile) {
        func resource(_ name: String) throws -> Data {
            guard let url = Bundle.main.url(forResource: name, withExtension: "json")
            else { throw ReadingError.invalidContent }
            return try Data(contentsOf: url)
        }
        var fileName = "study-v1.json"
        #if DEBUG
        if let name = ProcessInfo.processInfo.environment["ECHO_TEST_ID"], let uuid = UUID(uuidString: name) {
            fileName = "test-" + uuid.uuidString + ".json"
        }
        #endif
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                appropriateFor: nil, create: true)
        let bytes = try resource("Starter")
        let dictionary = Bundle.main.url(forResource:"English",withExtension:"elex").flatMap { try? Lexicon(url:$0) }
        let exam: Data? = dictionary == nil ? nil : (try? resource("Exam"))
        return try (Reading(data: bytes), Reading(data: bytes, supplement: resource("Learning"),lexicon:dictionary,exam:exam),
                    NotebookFile(url: base.appendingPathComponent(fileName)))
    }
}

private struct StudyTabs: View {
    @ObservedObject var session: StudySession
    var body: some View {
        TabView(selection:$session.tab) {
            LibraryView().tabItem { Label("阅读", systemImage:"book.fill") }.tag(StudySession.Tab.read)
            VocabularyView().tabItem { Label("生词本", systemImage:"bookmark.fill") }.tag(StudySession.Tab.vocabulary)
            ReviewView().tabItem { Label("复习", systemImage:"rectangle.stack.fill") }.tag(StudySession.Tab.review)
        }
        .environmentObject(session)
    }
}

private struct ReaderRoot: View {
    @State private var session: StudySession?
    @State private var failure: String?
    @State private var reload = 0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let session {
                StudyTabs(session:session)
                    .accentColor(scheme == .dark ? Ink.mint : Ink.pine)
                    .tint(scheme == .dark ? Ink.mint : Ink.pine)
            } else if let failure {
                ContentUnavailableView {
                    Label("学习资料暂时无法打开", systemImage: "book.closed")
                } description: {
                    Text(failure)
                } actions: {
                    Button("重试") { self.failure = nil; reload += 1 }
                }
            } else {
                ProgressView("正在打开本地材料")
            }
        }
        .task(id: reload) {
            guard session == nil else { return }
            do {
                let (sample, dictionary, file) = try await Task.detached(priority: .userInitiated) {
                    try StudySession.load()
                }.value
                if !Task.isCancelled { session = StudySession(sample: sample, dictionary: dictionary, file: file) }
            } catch { failure = error.localizedDescription }
        }
    }
}

struct StudyButton: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).frame(maxWidth:.infinity,minHeight:48).padding(.vertical,2)
            .foregroundStyle(scheme == .dark ? Ink.pine : .white)
            .background(scheme == .dark ? Ink.mint : Ink.pine, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
            .opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.4)
    }
}

extension View {
    func cardSurface() -> some View {
        self.padding(17).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 19))
    }
    func problem(_ message: Binding<String?>) -> some View {
        self.alert("暂时无法完成", isPresented: Binding(get: { message.wrappedValue != nil }, set: {
            if !$0 { message.wrappedValue = nil }
        })) { Button("知道了", role: .cancel) {} } message: { Text(message.wrappedValue ?? "") }
    }
}

struct Highlight: View {
    let source: SourceAnchor
    @Environment(\.colorScheme) private var mode
    var body: some View {
        let text = source.snapshot
        if let r = source.resolve(revision: source.revision, sentence: source.sentence, text: text) {
            (Text(String(text[..<r.lowerBound])) +
             Text(String(text[r])).bold().underline().foregroundColor(mode == .dark ? Ink.mint : Ink.pine) +
             Text(String(text[r.upperBound...])))
                .font(.system(.title3, design: .serif)).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        } else { Text(text) }
    }
}
