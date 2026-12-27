import SwiftUI
import EchoCore
import ImageIO
import Vision
import CoreML
import PhotosUI
import UniformTypeIdentifiers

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

struct ImagePreparation: View {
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
                        Text("\(image.width) × \(image.height)").monospacedDigit().font(.caption).foregroundStyle(Ink.secondaryText)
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
                        .font(.footnote).foregroundStyle(Ink.secondaryText)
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
