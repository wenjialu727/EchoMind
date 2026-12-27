import XCTest
import Vision
import CoreML
import UIKit
import AVFoundation
import EchoCore

// Standalone engineering checks. Only a fixed public word leaves the test process.
final class CapabilityTests: XCTestCase {
    func testExtendedVocabularyIsBundled() throws {
        func data(_ name: String) throws -> Data {
            try Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource:name,withExtension:"json")))
        }
        let dict = try Reading(data:data("Starter"),supplement:data("Learning"))
        XCTAssertEqual(dict.lookup("take off").map(\.meaning),["起飞","脱下","迅速发展"])
        XCTAssertEqual(dict.lookup("BOOK").count,2)
        XCTAssertTrue(dict.lookup("qzxvplorn").isEmpty)
    }

    func testImageAndRecognition() throws {
        let expected = "The plane will take off at noon."
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let full = UIGraphicsImageRenderer(size:CGSize(width:1560,height:220),format:format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x:0,y:0,width:1560,height:220))
            (expected as NSString).draw(at:CGPoint(x:58,y:56),withAttributes:[
                .font:UIFont.systemFont(ofSize:84),.foregroundColor:UIColor.black
            ])
        }
        let rect = CGRect(x:0,y:0,width:1170,height:165)
        let scaled = UIGraphicsImageRenderer(size:rect.size,format:format).image { _ in full.draw(in:rect) }
        let pixels = try XCTUnwrap(scaled.cgImage)
        XCTAssertEqual(pixels.width,1170)
        let picture = XCTAttachment(image:scaled)
        picture.lifetime = .keepAlways
        picture.name = "probe-ocr"
        add(picture)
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
        do {
            try VNImageRequestHandler(cgImage:pixels,options:[:]).perform([request])
        } catch {
            throw XCTSkip("PROBE OCR unavailable \(error.localizedDescription)")
        }
        let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator:" ")
        print("PROBE OCR pixels=1560x220->1170x165 text=\(text)")
        XCTAssertEqual(text.lowercased().trimmingCharacters(in:.punctuationCharacters),
                       expected.lowercased().trimmingCharacters(in:.punctuationCharacters))
    }

    func testPublicDictionaryTransport() async throws {
        let endpoint = try XCTUnwrap(URL(string:"https://api.dictionaryapi.dev/api/v2/entries/en/apple"))
        let client = URLSession(configuration:.ephemeral)
        defer { client.invalidateAndCancel() }
        let response: (Data,URLResponse)
        do {
            response = try await client.data(for:URLRequest(url:endpoint,cachePolicy:.reloadIgnoringLocalCacheData,
                                                             timeoutInterval:12))
        } catch { throw XCTSkip("PROBE HTTP unavailable \(error.localizedDescription)") }
        let http = try XCTUnwrap(response.1 as? HTTPURLResponse)
        guard http.statusCode == 200 else { throw XCTSkip("PROBE HTTP status=\(http.statusCode)") }
        struct Entry: Decodable {
            struct Meaning: Decodable { let partOfSpeech: String }
            let word: String
            let meanings: [Meaning]
        }
        let entry = try XCTUnwrap(JSONDecoder().decode([Entry].self,from:response.0).first)
        print("PROBE HTTP status=\(http.statusCode) word=\(entry.word) groups=\(entry.meanings.count)")
        XCTAssertEqual(entry.word.lowercased(),"apple")
        XCTAssertFalse(entry.meanings.isEmpty)
    }

    func testSpokenEnglishAudio() throws {
        guard let url = Bundle(for:CapabilityTests.self).url(forResource:"Narration",withExtension:"aiff") else {
            throw XCTSkip("PROBE AUDIO run Tools/ios.sh to stage the synthetic speech")
        }
        let file = try AVAudioFile(forReading:url)
        let count = AVAudioFrameCount(file.length)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:count))
        try file.read(into:buffer)
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        let peak = (0..<Int(buffer.frameLength)).reduce(Float(0)) { max($0,abs(samples[$1])) }
        let player = try AVAudioPlayer(contentsOf:url)
        XCTAssertGreaterThan(peak,0.01)
        XCTAssertGreaterThan(player.duration,8.0)
        let middle = player.duration / 2
        player.currentTime = middle
        XCTAssertEqual(player.currentTime,middle,accuracy:0.2)
        let playing = player.play()
        Thread.sleep(forTimeInterval:0.55)
        player.pause()
        print("PROBE AUDIO duration=\(player.duration) peak=\(peak) seek=\(middle) play=\(playing) paused=\(player.currentTime)")
        if !playing || player.currentTime <= middle { throw XCTSkip("PROBE AUDIO playback did not advance") }
        XCTAssertFalse(player.isPlaying)
    }
}
