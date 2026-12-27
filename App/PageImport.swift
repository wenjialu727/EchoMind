import SwiftUI
import PDFKit
import EchoCore

struct PDFInput: Identifiable, Sendable {
    let id = UUID()
    let bytes: Data
    let count: Int

    init(_ data: Data) throws {
        guard data.count <= TextImport.imageLimit else { throw MediaError.tooLarge }
        guard let doc = PDFDocument(data:data), !doc.isLocked, doc.allowsCopying, doc.pageCount > 0
        else { throw MediaError.locked }
        bytes = data; count = doc.pageCount
    }
    func read(first: Int,last: Int) throws -> ImportDraft {
        let pages = try PDFPages(first:first,last:last,count:count)
        guard let pdf = PDFDocument(data:bytes), !pdf.isLocked, pdf.allowsCopying else { throw MediaError.locked }
        let extracted = try (first...last).map { page -> String in
            try Task.checkCancellation()
            let body = pdf.page(at:page-1)?.string ?? ""
            guard body.count <= 20_000 else { throw StudyError.tooLong }
            return body
        }
        return ImportDraft(raw:try pages.body(extracted),pages:pages)
    }
}

struct PageImport: View {
    let input: PDFInput
    let complete: (ImportDraft) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var first = 1
    @State private var last = 1
    @State private var busy = false
    @State private var error: String?
    @State private var work: Task<Void,Never>?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("从第 \(first) 页",value:Binding(get:{ first },set:{
                        first = $0; last = min(max(last,first),first+11)
                    }),in:1...input.count).accessibilityIdentifier("pdf.first")
                    Stepper("到第 \(last) 页",value:$last,in:first...min(input.count,first+11))
                        .accessibilityIdentifier("pdf.last")
                    if input.count > 12 {
                        TextField("跳到起始页",value:Binding<Int?>(get:{first},set:{ value in
                            if let value, (1...input.count).contains(value) { first = value; last = value }
                        }),format:.number).keyboardType(.numberPad)
                    }
                } header: {
                    Text("共 \(input.count) 页 · 每次最多连续 12 页").accessibilityIdentifier("pdf.count")
                } footer: {
                    Text("导入可复制的文字和页码。请检查分栏与换行。扫描页可改用图片识别，PDF 文件不会另存。")
                }
                if let error { Text(error).foregroundStyle(Ink.secondaryText).accessibilityIdentifier("pdf.problem") }
                Button(busy ? "正在提取…" : "提取英文") { extract() }
                    .disabled(busy).accessibilityIdentifier("pdf.extract")
            }.navigationTitle("选择讲义页码").navigationBarTitleDisplayMode(.inline)
                .onAppear { last = min(input.count,12) }
                .toolbar { ToolbarItem(placement:.cancellationAction) {
                    Button("取消") { work?.cancel(); dismiss() }.accessibilityIdentifier("pdf.cancel")
                } }
                .onDisappear { work?.cancel() }
        }
    }

    private func extract() {
        let from = first, to = last, pdf = input
        busy = true; error = nil
        work = Task {
            defer { busy = false }
            do {
                let job = Task.detached(priority:.userInitiated) { try pdf.read(first:from,last:to) }
                let result = try await withTaskCancellationHandler(operation:{ try await job.value },onCancel:{ job.cancel() })
                guard !Task.isCancelled, from == first, to == last else { return }
                complete(result)
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
}
