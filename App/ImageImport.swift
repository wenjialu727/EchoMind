import SwiftUI
import EchoCore
import ImageIO
import Vision
import CoreML
import PhotosUI
import UniformTypeIdentifiers

struct ImportDraft: Sendable {
    let raw: String
    let photo: Data?
    var kind: ImportKind { photo == nil ? .txt : .image }
}

struct Scan: Identifiable, Sendable {
    let id = UUID()
    let original: Data
    let pixels: CGImage

    init(_ data: Data) throws {
        guard data.count <= TextImport.imageLimit else { throw ImportError.size }
        let options: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceShouldCacheImmediately:true,
            kCGImageSourceThumbnailMaxPixelSize:2400
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData,nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary)
        else { throw ImportError.noImage }
        original = data
        pixels = thumb
    }

    static func rotate(_ image: CGImage) throws -> CGImage {
        let width = image.width, height = image.height
        guard let context = CGContext(data:nil,width:height,height:width,bitsPerComponent:8,bytesPerRow:0,
                                      space:CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw ImportError.noImage }
        context.translateBy(x:0,y:CGFloat(width))
        context.rotate(by:-.pi/2)
        context.draw(image,in:CGRect(x:0,y:0,width:CGFloat(width),height:CGFloat(height)))
        guard let result = context.makeImage() else { throw ImportError.noImage }
        return result
    }

    static func recognize(_ image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false
        #if targetEnvironment(simulator)
        for (stage, devices) in try request.supportedComputeStageDevices {
            for device in devices {
                if case .cpu = device {
                    request.setComputeDevice(device,for:stage)
                    break
                }
            }
        }
        #endif
        try VNImageRequestHandler(cgImage:image,options:[:]).perform([request])
        let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator:"\n")
        guard text.range(of:#"\p{Latin}"#,options:.regularExpression) != nil else { throw ImportError.noText }
        return try TextImport.validate(text)
    }
}

enum FileInput {
    case text(String), image(Scan)

    static func read(_ url: URL) throws -> Self {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let txt = url.pathExtension.lowercased() == "txt"
        let limit = txt ? TextImport.limit : TextImport.imageLimit
        let file = try FileHandle(forReadingFrom:url)
        defer { try? file.close() }
        guard try file.seekToEnd() <= UInt64(limit) else { throw ImportError.size }
        try file.seek(toOffset:0)
        let data = try file.read(upToCount:limit+1) ?? Data()
        if txt { return .text(try TextImport.decode(data)) }
        return .image(try Scan(data))
    }
}

struct ImportBar: View {
    @Binding var text: String
    @Binding var draft: ImportDraft?
    @Binding var error: String?
    @Binding var loading: Bool
    @State private var file = false
    @State private var photo: PhotosPickerItem?
    @State private var scan: Scan?

    var body: some View {
        if let draft {
            Label(draft.photo == nil ? "TXT 已导入 · 修改后保留原稿" : "识别完成 · 请校对，原图和初稿将保留",
                  systemImage:draft.photo == nil ? "doc.plaintext" : "text.viewfinder")
                .font(.footnote.weight(.medium)).foregroundStyle(.tint)
                .accessibilityIdentifier("import.ready")
        } else if text.isEmpty || loading {
            HStack(spacing:12) {
                PhotosPicker(selection:$photo,matching:.images) {
                    Label("相册",systemImage:"photo")
                }.accessibilityIdentifier("import.photo")
                Button { file = true } label: {
                    Label("TXT / 图片",systemImage:"folder")
                }.accessibilityIdentifier("import.file")
                if loading { ProgressView() }
                #if DEBUG
                if let sample = ProcessInfo.processInfo.environment["ECHO_IMPORT_DATA"],
                   ProcessInfo.processInfo.environment["ECHO_TEST_ID"] != nil {
                    Button("测试") {
                        let txt = sample.hasPrefix("txt:")
                        let path = FileManager.default.temporaryDirectory.appendingPathComponent(txt ? "sample.txt" : "sample.png")
                        do {
                            try Data(base64Encoded:String(sample.dropFirst(4)))?.write(to:path,options:.atomic)
                            read(path)
                        } catch { self.error = error.localizedDescription }
                    }.accessibilityIdentifier("import.test")
                }
                #endif
            }.buttonStyle(.bordered).disabled(loading)
                .fileImporter(isPresented:$file,allowedContentTypes:[UTType(filenameExtension:"txt") ?? .plainText,.image]) { result in
                    switch result {
                    case .success(let url): read(url)
                    case .failure(let reason): error = reason.localizedDescription
                    }
                }
                .onChange(of:photo) { _, item in
                    guard let item else { return }
                    loading = true
                    Task {
                        defer { loading = false; photo = nil }
                        do {
                            guard let data = try await item.loadTransferable(type:Data.self) else { throw ImportError.noImage }
                            scan = try await Task.detached(priority:.userInitiated) { try Scan(data) }.value
                        } catch { self.error = error.localizedDescription }
                    }
                }
                .sheet(item:$scan) { input in
                    ImagePreparation(scan:input) { result in
                        scan = nil
                        draft = ImportDraft(raw:result,photo:input.original)
                        text = result
                    }
                }
        }
    }

    private func read(_ url: URL) {
        loading = true
        Task {
            defer { loading = false }
            do {
                switch try await Task.detached(priority:.userInitiated,operation:{ try FileInput.read(url) }).value {
                case .text(let value):
                    draft = ImportDraft(raw:value,photo:nil)
                    text = value
                case .image(let image): scan = image
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct ImagePreparation: View {
    let scan: Scan
    let finish: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var rotated: CGImage?
    @State private var showingOriginal = false
    @State private var trimming = false
    @State private var top = 0.0
    @State private var bottom = 0.0
    @State private var left = 0.0
    @State private var right = 0.0
    @State private var busy = false
    @State private var error: String?

    private var preview: CGImage {
        let base = rotated ?? scan.pixels
        let width = Double(base.width), height = Double(base.height)
        let box = CGRect(x:width*left,y:height*top,width:width*(1-left-right),height:height*(1-top-bottom))
        return base.cropping(to:box.integral) ?? base
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:15) {
                    Picker("图像对照",selection:$showingOriginal) {
                        Text("原图").tag(true)
                        Text("识别区域").tag(false)
                    }.pickerStyle(.segmented)
                    let image = showingOriginal ? scan.pixels : preview
                    Image(decorative:image,scale:1).resizable().scaledToFit()
                        .frame(maxWidth:.infinity).frame(height:225)
                        .background(Color.black.opacity(0.08),in:RoundedRectangle(cornerRadius:14))
                    HStack {
                        Text("\(image.width) × \(image.height)").monospacedDigit().font(.caption).foregroundStyle(.secondary)
                            .accessibilityIdentifier("scan.dimensions")
                        Spacer()
                        Button { rotate() } label: { Label("旋转",systemImage:"rotate.right") }
                            .accessibilityIdentifier("scan.rotate")
                        Button { showingOriginal = false; trimming.toggle() } label: { Label("裁切",systemImage:"crop") }
                            .accessibilityIdentifier("scan.crop")
                    }.buttonStyle(.bordered)
                    if trimming && !showingOriginal {
                        edge("上",$top)
                        edge("下",$bottom)
                        edge("左",$left)
                        edge("右",$right)
                    }
                    Text("在本机识别单页英文。请让文字保持正向，可裁掉页眉、页脚和边框。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("还原图片") { rotated = nil; reset() }
                }.padding().disabled(busy)
            }.navigationTitle("图片校正").navigationBarTitleDisplayMode(.inline)
                .safeAreaInset(edge:.bottom) {
                    Button { recognize() } label: {
                        if busy { ProgressView() } else { Text("识别所选区域") }
                    }.buttonStyle(StudyButton()).disabled(busy || showingOriginal)
                        .padding().background(.bar).accessibilityIdentifier("scan.recognize")
                }
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() }.disabled(busy) }
                }
                .interactiveDismissDisabled(busy).problem($error)
        }
    }

    private func edge(_ name: String, _ value: Binding<Double>) -> some View {
        HStack {
            Text(name)
            Slider(value:value,in:0...0.45,step:0.01).accessibilityLabel("裁切" + name)
            Text(value.wrappedValue,format:.percent).monospacedDigit().frame(width:52)
        }.font(.subheadline)
    }

    private func reset() {
        top = 0; bottom = 0; left = 0; right = 0
        showingOriginal = false
    }

    private func rotate() {
        let image = rotated ?? scan.pixels
        busy = true
        Task {
            defer { busy = false }
            do {
                rotated = try await Task.detached(priority:.userInitiated) { try Scan.rotate(image) }.value
                reset()
            } catch { self.error = error.localizedDescription }
        }
    }

    private func recognize() {
        let image = preview
        busy = true
        Task {
            defer { busy = false }
            do {
                let result = try await Task.detached(priority:.userInitiated) { try Scan.recognize(image) }.value
                finish(result)
            } catch { self.error = error.localizedDescription }
        }
    }
}
