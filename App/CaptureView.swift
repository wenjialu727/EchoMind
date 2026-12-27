import SwiftUI
import AVFoundation
import EchoCore

struct CameraView: UIViewControllerRepresentable {
    let finish: (Data?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController,context: Context) {}
    final class Coordinator: NSObject,UINavigationControllerDelegate,UIImagePickerControllerDelegate {
        let finish: (Data?) -> Void
        init(_ finish: @escaping (Data?) -> Void) { self.finish = finish }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey:Any]) {
            finish((info[.originalImage] as? UIImage)?.jpegData(compressionQuality:0.9) ?? Data())
        }
    }
}

@MainActor
final class VoiceCapture: ObservableObject {
    enum Phase { case idle, requesting, live, paused, ended }
    @Published private(set) var phase = Phase.idle
    @Published private(set) var elapsed = 0.0
    @Published var message: String?
    private var recorder: AVAudioRecorder?
    private let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".m4a")
    private var active = false

    func begin() async {
        guard phase == .idle else { return }
        phase = .requesting
        let granted = await AVAudioApplication.requestRecordPermission()
        guard phase == .requesting, !Task.isCancelled else { return }
        guard granted else {
            phase = .idle
            message = "未获得麦克风权限。可以从文件导入录音，或在系统设置中授权。"
            return
        }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playAndRecord,mode:.default,options:.defaultToSpeaker)
            try audio.setActive(true)
            active = true
            let next = try AVAudioRecorder(url:url,settings:[
                AVFormatIDKey:kAudioFormatMPEG4AAC, AVSampleRateKey: 44100,
                AVNumberOfChannelsKey:1, AVEncoderBitRateKey:64000
            ])
            guard next.record(forDuration:AudioTrack.limit-0.5) else { throw MediaError.audio }
            recorder = next
            phase = .live
        } catch {
            close()
            message = "录音无法开始，请检查麦克风或从文件导入。"
        }
    }
    func sampleTime() {
        guard phase == .live, let recorder else { return }
        if recorder.isRecording { elapsed = recorder.currentTime }
        else { end() }
    }
    func pause() {
        guard phase == .live else { return }
        recorder?.pause()
        phase = .paused
    }
    func resume() {
        guard phase == .paused, let recorder else { return }
        if recorder.record(forDuration:max(0.1,AudioTrack.limit-0.5-recorder.currentTime)) { phase = .live }
        else { end() }
    }
    func end() {
        guard phase == .live || phase == .paused else { return }
        recorder?.stop()
        recorder = nil
        deactivate()
        phase = .ended
    }
    private func deactivate() {
        if active {
            let session = AVAudioSession.sharedInstance()
            try? session.setActive(false,options:.notifyOthersOnDeactivation)
            try? session.setCategory(.playback)
            active = false
        }
    }
    func finish() throws -> AudioAsset {
        end()
        guard phase == .ended else { throw MediaError.audio }
        return try AudioAsset(bytes:Data(contentsOf:url),suffix:"m4a",recorded:true)
    }
    func close() {
        recorder?.stop()
        recorder = nil
        phase = .idle
        elapsed = 0
        try? FileManager.default.removeItem(at:url)
        deactivate()
    }
}

struct RecordingView: View {
    let complete: (AudioAsset) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @StateObject private var mic = VoiceCapture()
    @State private var discard = false
    var body: some View {
        NavigationStack {
            VStack(spacing:22) {
                Spacer()
                Image(systemName:"waveform.circle.fill").font(.system(size:68)).foregroundStyle(.tint)
                Text(String(format:"%02d:%02d",Int(mic.elapsed)/60,Int(mic.elapsed)%60))
                    .font(.system(size:46,weight:.semibold,design:.rounded)).monospacedDigit()
                Text("录制已获许可的英文片段，最长 3 分钟。\n结束后可以试听、转写并校对。")
                    .font(.subheadline).foregroundStyle(Ink.secondaryText).multilineTextAlignment(.center)
                Spacer()
                switch mic.phase {
                case .idle: Button("开始录音") { Task { await mic.begin() } }.buttonStyle(StudyButton())
                case .requesting: ProgressView("正在请求麦克风权限")
                case .live, .paused, .ended:
                    if mic.phase == .live { Button("暂停") { mic.pause() } }
                    if mic.phase == .paused { Button("继续录音") { mic.resume() } }
                    Button("结束并试听") {
                        do { complete(try mic.finish()) } catch { mic.message = error.localizedDescription }
                    }.buttonStyle(StudyButton())
                }
            }.padding(24)
                .navigationTitle("录制英语").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) {
                    Button("取消") {
                        if mic.phase == .idle || mic.phase == .requesting { dismiss() }
                        else { mic.pause(); discard = true }
                    }
                } }
                .interactiveDismissDisabled(mic.phase != .idle)
                .confirmationDialog("放弃这段未保存的录音？",isPresented:$discard,titleVisibility:.visible) {
                    Button("放弃录音",role:.destructive) { dismiss() }
                    Button("继续编辑",role:.cancel) {}
                }
                .task {
                    while !Task.isCancelled {
                        do { try await Task.sleep(for:.milliseconds(150)) } catch { return }
                        mic.sampleTime()
                    }
                }
                .onChange(of:scene) { _, value in if value != .active { mic.pause() } }
                .onReceive(NotificationCenter.default.publisher(for:AVAudioSession.interruptionNotification)) { _ in mic.end() }
                .onDisappear { mic.close() }
                .problem($mic.message)
        }
    }
}
