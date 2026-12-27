import Foundation
import AVFoundation
import AudioToolbox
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

    /// Pull one finite stream of mono PCM. ExtAudioFile applies the codec, downmix
    /// and sample rate conversion together. A final short block is valid audio.
    static func samples(_ url: URL) throws -> [Float] {
        var source: ExtAudioFileRef?
        guard ExtAudioFileOpenURL(url as CFURL, &source) == noErr, let file = source
        else { throw MediaError.audio }
        defer { ExtAudioFileDispose(file) }

        var input = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard ExtAudioFileGetProperty(file,kExtAudioFileProperty_FileDataFormat,&size,&input) == noErr,
              (8_000...96_000).contains(input.mSampleRate), (1...2).contains(input.mChannelsPerFrame)
        else { throw MediaError.audio }

        var target = AudioStreamBasicDescription(
            mSampleRate:16_000, mFormatID:kAudioFormatLinearPCM,
            mFormatFlags:kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket:4, mFramesPerPacket:1, mBytesPerFrame:4,
            mChannelsPerFrame:1, mBitsPerChannel:32, mReserved:0)
        guard ExtAudioFileSetProperty(file,kExtAudioFileProperty_ClientDataFormat,
                                      UInt32(MemoryLayout<AudioStreamBasicDescription>.size),&target) == noErr
        else { throw MediaError.audio }

        var mono = [Float]()
        var block = [Float](repeating:0,count:8192)
        while true {
            try Task.checkCancellation()
            var count = UInt32(block.count)
            let status = block.withUnsafeMutableBytes { storage -> OSStatus in
                let samples = AudioBuffer(mNumberChannels:1, mDataByteSize:UInt32(storage.count),
                                          mData:storage.baseAddress)
                var list = AudioBufferList(mNumberBuffers:1,mBuffers:samples)
                return ExtAudioFileRead(file,&count,&list)
            }
            guard status == noErr, Int(count) <= block.count else { throw MediaError.audio }
            if count == 0 { break }
            guard mono.count + Int(count) <= 16_000 * 181 else { throw MediaError.duration }
            mono.append(contentsOf:block.prefix(Int(count)))
        }
        guard mono.count >= 15_000 else { throw MediaError.duration }
        let loud = mono.lazy.filter { abs($0) > 0.008 }.prefix(400)
        guard loud.count >= 400 else { throw MediaError.silence }
        return mono
    }
}
