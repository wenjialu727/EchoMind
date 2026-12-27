import SwiftUI
import AVFoundation
import EchoCore

@MainActor
final class ListeningPlayer: ObservableObject {
    @Published private(set) var playing = false
    @Published private(set) var loaded = false
    @Published var position = 0.0
    @Published var rate: Float = 1 { didSet { player?.rate = rate } }
    @Published var loop: ListeningRange?
    @Published var failure: String?
    private var player: AVAudioPlayer?
    private var scrubbing = false

    func open(_ audio: AVAudioPlayer, track: AudioTrack) {
        guard audio.prepareToPlay() else { failure = "无法开始试听，文字仍可使用。"; return }
        audio.enableRate = true
        audio.rate = rate
        player = audio
        loop = track.segment
        seek(track.segment?.start ?? 0)
        loaded = true
    }
    func seek(_ value: Double) {
        guard let player else { return }
        position = max(0,min(player.duration,value))
        player.currentTime = position
    }
    func scrub(_ active: Bool) {
        scrubbing = active
        if active { player?.pause() }
        else {
            seek(loop?.restartIfNeeded(position) ?? position)
            if playing { start() }
        }
    }
    func start() {
        guard let player else { return }
        seek(loop?.restartIfNeeded(position) ?? (position >= player.duration - 0.03 ? 0 : position))
        playing = player.play()
        if !playing { failure = "暂时不能播放，请检查音频输出。" }
    }
    func pause() {
        player?.pause()
        playing = false
        scrubbing = false
    }
    func tick() {
        guard let player, playing, !scrubbing else { return }
        if let loop, player.currentTime >= loop.end || !player.isPlaying {
            seek(loop.start)
            if !player.isPlaying { start() }
        } else if !player.isPlaying {
            pause()
            seek(0)
        } else { position = player.currentTime }
    }
}

struct ListeningPanel: View {
    let track: AudioTrack
    var bytes: Data?
    var file: URL?
    var remember: ((ListeningRange?) throws -> Void)?
    var blocked = false
    var controlID = "audio"
    @StateObject private var engine = ListeningPlayer()
    @Environment(\.scenePhase) private var phase
    @State private var expanded = false
    @State private var point: Double?
    @State private var message: String?

    private func clock(_ time: Double) -> String {
        String(format:"%d:%02d",Int(time)/60,Int(time)%60)
    }
    private func boundary(_ time: Double) -> String {
        let ticks = Int((time * 10).rounded())
        return String(format:"%d:%02d.%d",ticks / 600,(ticks / 10) % 60,ticks % 10)
    }

    private func restore(_ saved: ListeningRange) {
        point = nil
        engine.loop = saved
        engine.seek(saved.start)
        message = nil
    }
    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:11) {
                Button { if engine.playing { engine.pause() } else { engine.start() } } label: {
                    Image(systemName:engine.playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size:37))
                }.accessibilityIdentifier(controlID+".play").accessibilityLabel(engine.playing ? "暂停" : "播放")
                Button { engine.seek(max(engine.loop?.start ?? 0,engine.position-5)) } label: {
                    Image(systemName:"gobackward.5").font(.title3).frame(width:32,height:38)
                }.accessibilityLabel("回退五秒").accessibilityIdentifier(controlID+".back")
                Text(clock(engine.position)+" / "+clock(track.duration))
                    .font(.caption.monospacedDigit()).minimumScaleFactor(0.8).lineLimit(1)
                    .accessibilityIdentifier(controlID+".clock")
                Spacer(minLength:1)
                Menu {
                    ForEach([Float(0.75),1,1.25,1.5],id:\.self) { speed in
                        Button(String(format:"%g×",speed)) { engine.rate = speed }
                    }
                } label: { Text(String(format:"%g×",engine.rate)).font(.subheadline.bold()) }
                    .accessibilityIdentifier(controlID+".speed")
                if remember != nil {
                    Button { expanded.toggle() } label: {
                        Image(systemName:"repeat").font(.headline).frame(width:34,height:36)
                            .background(Color.accentColor.opacity(expanded ? 0.2 : 0.06),in:Circle())
                    }.accessibilityLabel("设置循环片段").accessibilityIdentifier(controlID+".range")
                }
            }
            Slider(value:$engine.position,in:0...track.duration,onEditingChanged:engine.scrub)
                .accessibilityLabel("播放位置").accessibilityIdentifier(controlID+".slider")
            if let range = engine.loop {
                HStack {
                    let title = range == track.segment ? "材料共用片段" : "片段"
                    Label("\(title) \(boundary(range.start)) – \(boundary(range.end))",systemImage:"repeat")
                        .accessibilityIdentifier(controlID+".loop")
                    Spacer()
                    Button("听全文") { engine.loop = nil; point = nil; message = nil; engine.seek(0) }
                        .accessibilityIdentifier(controlID+".all")
                }.font(.footnote.bold())
            } else if let saved = track.segment, point == nil {
                Button { restore(saved) } label: {
                    Label("回到材料共用片段 \(boundary(saved.start)) – \(boundary(saved.end))",systemImage:"repeat")
                        .font(.footnote.bold()).frame(minHeight:36)
                }.accessibilityIdentifier(controlID+".restore")
            }
            if expanded, let remember {
                HStack {
                    Button("设起点") {
                        point = engine.position
                        engine.loop = nil
                        message = "起点 \(boundary(engine.position)) · 移动进度条再设终点"
                    }.accessibilityIdentifier(controlID+".a")
                    Button("设终点") {
                        do {
                            let range = try ListeningRange(start:point ?? 0,end:engine.position,duration:track.duration)
                            engine.loop = range
                            engine.seek(range.start)
                            message = track.segment == nil ? "已选片段，点播放循环试听" : "记住后将替换本材料的共用片段"
                        } catch { message = error.localizedDescription }
                    }.disabled(point == nil).accessibilityIdentifier(controlID+".b")
                    Spacer(minLength:2)
                    Button(engine.loop != nil ? "记住片段" : (point != nil ? "取消选段" : "清除共用片段")) {
                        if engine.loop == nil, point != nil {
                            point = nil
                            message = nil
                            if let saved = track.segment { restore(saved) }
                            return
                        }
                        do {
                            try remember(engine.loop)
                            message = engine.loop == nil ? "已清除本材料的共用片段" : "已记住 · 本材料的所有版本和收藏共用此片段"
                            expanded = false
                            point = nil
                        } catch { message = error.localizedDescription }
                    }.disabled(engine.loop == nil && track.segment == nil && point == nil)
                        .accessibilityIdentifier(controlID+".remember")
                }.buttonStyle(.bordered).font(.footnote.bold())
            }
            if let message { Text(message).font(.footnote).accessibilityIdentifier(controlID+".status") }
            else if expanded { Text("用进度条选段。本材料的所有版本和收藏共用最近记住的片段。").font(.footnote).foregroundStyle(Ink.secondaryText) }
            if let failure = engine.failure { Text(failure).font(.footnote).foregroundStyle(Ink.secondaryText) }
        }.padding(14).background(Ink.surface,in:RoundedRectangle(cornerRadius:16))
            .disabled(!engine.loaded || blocked)
            .onAppear {
                guard !engine.loaded else { return }
                do {
                    if let bytes { engine.open(try AVAudioPlayer(data:bytes),track:track) }
                    else if let file { engine.open(try AVAudioPlayer(contentsOf:file),track:track) }
                    else { throw MediaError.audio }
                } catch { engine.failure = "原声不可用，文字和收藏仍可使用。" }
            }
            .task(id:engine.playing) {
                while engine.playing && !Task.isCancelled {
                    do { try await Task.sleep(for:.milliseconds(55)) } catch { return }
                    engine.tick()
                }
            }
            .onChange(of:phase) { _, state in if state != .active { engine.pause() } }
            .onChange(of:blocked) { _, value in if value { engine.pause() } }
            .onReceive(NotificationCenter.default.publisher(for:AVAudioSession.interruptionNotification)) { _ in engine.pause() }
            .onDisappear { engine.pause() }
    }
}

struct SourceMedia: View {
    let revision: Revision
    var editable = false
    var blocked = false
    var controlID = "audio"
    @EnvironmentObject private var session: StudySession
    var body: some View {
        if let media = session.book.media?[revision.document] {
            switch media {
            case .pdf(let pages):
                Label(pages.title,systemImage:"doc.richtext")
                    .font(.footnote.bold()).foregroundStyle(Ink.secondaryText).accessibilityIdentifier("pdf.source")
            case .audio(let track):
                ListeningPanel(track:track,file:session.audioURL(revision.document,suffix:track.suffix),
                               remember:editable ? save : nil,blocked:blocked,controlID:controlID)
            }
        }
    }
    private func save(_ range: ListeningRange?) throws {
        try session.change { try $0.setSegment(range,document:revision.document) }
    }
}
