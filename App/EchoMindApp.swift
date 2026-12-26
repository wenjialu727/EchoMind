import SwiftUI
import EchoCore

@main
struct EchoMindApp: App {
    var body: some Scene {
        WindowGroup {
            ReaderRoot()
        }
    }
}

private struct ReaderRoot: View {
    @State private var reading: Reading?
    @State private var failed = false

    var body: some View {
        Group {
            if let reading {
                ReaderScene(reading: reading)
            } else if failed {
                ContentUnavailableView("样文未能读取", systemImage: "book.closed",
                                       description: Text("请检查安装包中的本地词条与阅读材料。"))
            } else {
                ProgressView("正在打开样文")
            }
        }
        .task {
            guard reading == nil else { return }
            do {
                guard let url = Bundle.main.url(forResource: "Starter", withExtension: "json")
                else { throw ReadingError.invalidContent }
                let loaded = try await Task.detached(priority: .userInitiated) {
                    try Reading(data: Data(contentsOf: url))
                }.value
                if !Task.isCancelled { reading = loaded }
            } catch { failed = true }
        }
    }
}
