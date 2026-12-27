import Foundation
import AVFoundation
import EchoCore
import whisper

struct AudioAsset: Identifiable, Sendable {
    let id = UUID()
    let bytes: Data
    let track: AudioTrack

    init(bytes: Data, suffix: String, recorded: Bool = false) throws {
        guard bytes.count <= TextImport.imageLimit else { throw MediaError.tooLarge }
        guard !bytes.isEmpty, let player = try? AVAudioPlayer(data:bytes) else { throw MediaError.audio }
        track = try AudioTrack(duration:player.duration,suffix:suffix,recorded:recorded)
        self.bytes = bytes
    }
}

/// One CPU inference at a time. We do not log, upload, or synthesize any of the transcript.
actor SpeechEngine {
    static let shared = SpeechEngine()

    func recognize(_ asset: AudioAsset) throws -> String {
        try Task.checkCancellation()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(asset.track.suffix)
        defer { try? FileManager.default.removeItem(at:file) }
        try asset.bytes.write(to:file,options:[.atomic,.completeFileProtection])
        let mono = try Self.samples(file)
        try Task.checkCancellation()
        guard let path = Bundle.main.path(forResource:"ggml-tiny.en-q5_1",ofType:"bin") else { throw MediaError.unavailable }
        var settings = whisper_context_default_params()
        settings.use_gpu = false
        guard let context = path.withCString({ whisper_init_from_file_with_params($0,settings) })
        else { throw MediaError.unavailable }
        defer { whisper_free(context) }
        var parameters = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
        parameters.n_threads = Int32(min(4,max(1,ProcessInfo.processInfo.activeProcessorCount-1)))
        parameters.no_context = true
        parameters.print_progress = false
        parameters.print_realtime = false
        parameters.print_timestamps = false
        parameters.print_special = false
        parameters.suppress_nst = true
        parameters.abort_callback = { _ in Task.isCancelled }
        let status = "en".withCString { language in
            parameters.language = language
            return mono.withUnsafeBufferPointer { whisper_full(context,parameters,$0.baseAddress,Int32($0.count)) }
        }
        try Task.checkCancellation()
        guard status == 0 else { throw MediaError.speech }
        var text = ""
        for index in 0..<whisper_full_n_segments(context) {
            guard let ptr = whisper_full_get_segment_text(context,index) else { continue }
            let line = String(cString:ptr).trimmingCharacters(in:.whitespacesAndNewlines)
            if !line.isEmpty { text += (text.isEmpty ? "" : " ") + line }
        }
        guard let checked = try? TextImport.validate(text) else { throw MediaError.speech }
        return checked
    }

    static func samples(_ url: URL) throws -> [Float] {
        guard let file = try? AVAudioFile(forReading:url) else { throw MediaError.audio }
        let input = file.processingFormat
        guard (8_000...96_000).contains(input.sampleRate), (1...2).contains(input.channelCount),
              file.length > 0, Double(file.length) / input.sampleRate <= AudioTrack.limit + 0.2,
              let output = AVAudioFormat(commonFormat:.pcmFormatFloat32,sampleRate:16_000,channels:1,interleaved:false),
              let converter = AVAudioConverter(from:input,to:output),
              let source = AVAudioPCMBuffer(pcmFormat:input,frameCapacity:8192),
              let buffer = AVAudioPCMBuffer(pcmFormat:output,frameCapacity:16_384)
        else { throw MediaError.audio }
        var mono = [Float]()
        while true {
            try Task.checkCancellation()
            var failure: NSError?
            let status = converter.convert(to:buffer,error:&failure) { packets, flag in
                do {
                    try file.read(into:source,frameCount:min(packets,source.frameCapacity))
                    if source.frameLength > 0 { flag.pointee = .haveData; return source }
                } catch { flag.pointee = .noDataNow; return nil }
                flag.pointee = .endOfStream
                return nil
            }
            guard status != .error, status != .inputRanDry, failure == nil,
                  let samples = buffer.floatChannelData?[0] else { throw MediaError.audio }
            mono.append(contentsOf:UnsafeBufferPointer(start:samples,count:Int(buffer.frameLength)))
            if mono.count > 16_000 * 181 { throw MediaError.duration }
            if status == .endOfStream { break }
            if buffer.frameLength == 0 { throw MediaError.audio }
        }
        guard mono.count >= 15_000 else { throw MediaError.duration }
        let loud = mono.lazy.filter { abs($0) > 0.008 }.prefix(400)
        guard loud.count >= 400 else { throw MediaError.silence }
        return mono
    }
}
