import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import AVFoundation
import EchoCore

struct ImportDraft: Sendable {
    var raw: String
    var photo: Data? = nil
    var pages: PDFPages? = nil
    var audio: AudioAsset? = nil
    var media: MaterialMedia? {
        if let audio { return .audio(audio.track) }
        if let pages { return .pdf(pages) }
        return nil
    }
    var kind: ImportKind {
        if audio != nil { return .audio }
        if pages != nil { return .pdf }
        return photo == nil ? .txt : .image
    }
    var title: String {
        if let pages { return pages.title + " · 请检查分栏和换行" }
        return photo == nil ? "TXT 已导入 · 请检查正文" : "识别完成 · 请校对正文"
    }
    var saveNote: String {
        switch kind {
        case .image: return "本机保留整张原图和识别初稿"
        case .audio: return raw.isEmpty ? "本机保留完整原声" : "本机保留完整原声和转写初稿"
        case .pdf: return "本机保留提取原文和页码"
        case .txt: return "本机保留 TXT 原稿"
        }
    }
}

enum FileInput {
    case text(String), image(Scan), pdf(PDFInput), audio(AudioAsset)
    static func read(_ url: URL) throws -> Self {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let ext = url.pathExtension.lowercased()
        let limit = ext == "txt" ? TextImport.limit : TextImport.imageLimit
        let file = try FileHandle(forReadingFrom:url)
        defer { try? file.close() }
        guard try file.seekToEnd() <= UInt64(limit) else {
            if ext == "txt" { throw ImportError.size }
            throw MediaError.tooLarge
        }
        try file.seek(toOffset:0)
        let data = try file.read(upToCount:limit+1) ?? Data()
        try Task.checkCancellation()
        if ext == "txt" { return .text(try TextImport.decode(data)) }
        if ext == "pdf" { return .pdf(try PDFInput(data)) }
        if AudioTrack.formats.contains(ext) { return .audio(try AudioAsset(bytes:data,suffix:ext)) }
        if UTType(filenameExtension:ext)?.conforms(to:.audio) == true { throw MediaError.audio }
        return .image(try Scan(data))
    }
}

struct ImportBar: View {
    @Binding var text: String
    @Binding var draft: ImportDraft?
    @Binding var error: String?
    @Binding var loading: Bool
    @Binding var recognizing: Bool
    @State private var file = false
    @State private var photo: PhotosPickerItem?
    @State private var scan: Scan?
    @State private var pdf: PDFInput?
    @State private var camera = false
    @State private var recording = false
    @State private var work: Task<Void,Never>?
    @State private var generation: UUID?

    var body: some View {
        Group {
            if let draft {
                if let audio = draft.audio { preview(audio) }
                else {
                    Label(draft.title,systemImage:draft.photo == nil ? "doc.plaintext" : "text.viewfinder")
                        .font(.footnote.weight(.medium)).foregroundStyle(.tint)
                        .accessibilityIdentifier("import.ready")
                }
            } else if text.isEmpty || loading {
                actions
            }
        }
        .fileImporter(isPresented:$file,allowedContentTypes:[UTType(filenameExtension:"txt") ?? .plainText,.image,.pdf]
            + AudioTrack.formats.compactMap { UTType(filenameExtension:$0) }) { result in
            switch result {
            case .success(let url): read(url)
            case .failure(let reason):
                if (reason as NSError).code != NSUserCancelledError { error = reason.localizedDescription }
            }
        }
        .onChange(of:photo) { _, item in
            guard let item else { return }
            load {
                guard let data = try await item.loadTransferable(type:Data.self) else { throw ImportError.noImage }
                return try await Task.detached(priority:.userInitiated) { FileInput.image(try Scan(data)) }.value
            }
        }
        .sheet(item:$scan) { input in
            ImagePreparation(scan:input) { result in
                scan = nil
                apply(ImportDraft(raw:result,photo:input.original))
            }
        }
        .sheet(item:$pdf) { input in
            PageImport(input:input) { value in pdf = nil; apply(value) }
        }
        .sheet(isPresented:$recording) {
            RecordingView { value in recording = false; apply(ImportDraft(raw:"",audio:value)) }
        }
        .fullScreenCover(isPresented:$camera) {
            CameraView { bytes in
                camera = false
                if let bytes {
                    load { try await Task.detached(priority:.userInitiated) { FileInput.image(try Scan(bytes)) }.value }
                }
            }.ignoresSafeArea()
        }
        .onDisappear { stop() }
    }

    private var actions: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:9) {
                Button { file = true } label: { icon("文件","folder") }
                    .accessibilityIdentifier("import.file")
                PhotosPicker(selection:$photo,matching:.images) { icon("相册","photo") }
                    .accessibilityIdentifier("import.photo")
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { takePhoto() } label: { icon("拍照","camera") }.accessibilityIdentifier("import.camera")
                }
                #if !targetEnvironment(simulator)
                Button { recording = true } label: { icon("录音","mic") }.accessibilityIdentifier("import.record")
                #endif
                #if DEBUG
                if let sample = ProcessInfo.processInfo.environment["ECHO_IMPORT_DATA"],
                   ProcessInfo.processInfo.environment["ECHO_TEST_ID"] != nil {
                    if sample == "aud:" && Bundle.main.url(forResource:"Listening",withExtension:"m4a") == nil
                        && Bundle.main.url(forResource:"Listening",withExtension:"aiff") == nil {
                        Text("缺少测试音频").accessibilityIdentifier("import.missingAudio")
                    } else {
                        Button { testFile(sample) } label: { icon("测试","doc.badge.plus") }
                            .accessibilityIdentifier("import.test")
                    }
                }
                #endif
            }.buttonStyle(.plain).disabled(loading)
            if loading { ProgressView("正在读取…").font(.caption) }
            else { Text("文件支持 TXT、文字 PDF、图片和 3 分钟内的音频").font(.caption).foregroundStyle(Ink.secondaryText) }
        }
    }

    private func icon(_ name: String,_ symbol: String) -> some View {
        VStack(spacing:5) {
            Image(systemName:symbol).font(.title3)
            Text(name).font(.subheadline.bold())
        }.frame(maxWidth:.infinity,minHeight:66)
            .foregroundStyle(.tint)
            .background(Ink.surface,in:RoundedRectangle(cornerRadius:14))
    }

    private func preview(_ audio: AudioAsset) -> some View {
        VStack(spacing:8) {
            ListeningPanel(track:audio.track,bytes:audio.bytes,blocked:recognizing)
            HStack {
                if recognizing {
                    ProgressView()
                    Text("本机转写中").font(.footnote)
                    Spacer()
                    Button("停止转写") { stop() }.accessibilityIdentifier("audio.cancel")
                } else if text.isEmpty && draft?.raw.isEmpty == true {
                    Text("试听后可手动补文").font(.footnote).foregroundStyle(Ink.secondaryText)
                    Spacer()
                    Button("转写英文") { transcribe(audio) }.buttonStyle(.borderedProminent).foregroundStyle(Ink.actionText)
                        .accessibilityIdentifier("audio.transcribe")
                } else if let raw = draft?.raw, !raw.isEmpty {
                    Text("本机转写完成 · 请校对").font(.footnote).foregroundStyle(Ink.secondaryText)
                        .accessibilityIdentifier("audio.ready")
                    Spacer()
                    if text.isEmpty { Button("恢复初稿") { text = raw } }
                } else {
                    Label("手工听写",systemImage:"waveform").font(.footnote).foregroundStyle(.tint)
                    Spacer()
                }
            }.font(.subheadline.bold())
        }
    }

    private func stop() {
        generation = nil
        work?.cancel()
        work = nil
        recognizing = false
    }
    private func transcribe(_ asset: AudioAsset) {
        guard !recognizing, text.isEmpty else { return }
        let id = UUID()
        generation = id
        recognizing = true
        work = Task {
            defer { if generation == id { recognizing = false; work = nil } }
            do {
                let raw = try await SpeechEngine.shared.recognize(asset)
                guard !Task.isCancelled, generation == id, text.isEmpty, draft?.audio?.id == asset.id else { return }
                draft?.raw = raw
                text = raw
            } catch { if !Task.isCancelled && generation == id { self.error = error.localizedDescription } }
        }
    }

    private func apply(_ value: ImportDraft) {
        guard draft == nil && text.isEmpty else { error = "草稿已变化，已保留你的输入。"; return }
        draft = value
        text = value.raw
    }
    private func load(_ operation: @escaping () async throws -> FileInput) {
        guard !loading else { return }
        loading = true
        Task {
            defer { loading = false; photo = nil }
            do {
                switch try await operation() {
                case .text(let value): apply(ImportDraft(raw:value))
                case .image(let image): scan = image
                case .pdf(let input): pdf = input
                case .audio(let audio): apply(ImportDraft(raw:"",audio:audio))
                }
            } catch { self.error = error.localizedDescription }
        }
    }
    private func read(_ url: URL) {
        load { try await Task.detached(priority:.userInitiated) { try FileInput.read(url) }.value }
    }
    private func takePhoto() {
        Task {
            if await AVCaptureDevice.requestAccess(for:.video), UIImagePickerController.isSourceTypeAvailable(.camera) {
                camera = true
            } else { error = "相机不可用，可通过相册或文件导入图片。" }
        }
    }
    #if DEBUG
    private func testFile(_ sample: String) {
        if sample == "aud:", let url = Bundle.main.url(forResource:"Listening",withExtension:"m4a")
            ?? Bundle.main.url(forResource:"Listening",withExtension:"aiff") {
            print("PROBE ASSET",url.pathExtension)
            read(url)
            return
        }
        let ext = String(sample.prefix(3))
        guard ["txt","png","pdf","m4a","wav"].contains(ext) else { return }
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("sample."+ext)
        do {
            guard let data = Data(base64Encoded:String(sample.dropFirst(4))) else { throw MediaError.invalid }
            try data.write(to:path,options:.atomic)
            read(path)
        } catch { self.error = error.localizedDescription }
    }
    #endif
}
