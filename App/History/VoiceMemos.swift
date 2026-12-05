import AVFoundation
import SwiftUI

/// Voice memos: recordings kept as audio (AAC in Documents/Memos, only on this iPhone, out of iCloud backups like
/// the rest of Documents' History) and in History as text, transcribed on device after the recording stops.
enum VoiceMemos {
    static var dir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Memos", isDirectory: true)
    }

    static func url(_ name: String) -> URL { dir.appendingPathComponent(name) }

    static func delete(_ name: String) { try? FileManager.default.removeItem(at: url(name)) }

    static func deleteAll() { try? FileManager.default.removeItem(at: dir) }

    /// A recording the keyboard left in the App Group (WAV) into Documents/Memos as AAC; the WAV is removed.
    /// Returns its file name (nil: unreadable).
    static func importWAV(_ url: URL) -> String? {
        defer { try? FileManager.default.removeItem(at: url) }
        guard let file = try? AVAudioFile(forReading: url), file.length > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil, let ch = buffer.floatChannelData?[0] else { return nil }
        let samples = Array(UnsafeBufferPointer(start: ch, count: Int(buffer.frameLength)))
        return try? write(samples, sampleRate: file.processingFormat.sampleRate)
    }

    /// The shortest recording kept without words (1 s at 16 kHz): shorter, a slip of the finger
    static let minimumSamples = 16000

    /// The longest a dictation's audio is kept (16 kHz float in memory until it's written: ~77 MB)
    static let maxKeptSeconds = 20 * 60.0

    /// Mic audio (mono float) written as AAC into Documents/Memos; returns its file name.
    static func write(_ samples: [Float], sampleRate: Double = 16000) throws -> String {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = "memo-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(4)).m4a"
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(samples.count, 1)))
        else { throw CocoaError(.fileWriteUnknown) }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        do {
            let file = try AVAudioFile(forWriting: url(name), settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ], commonFormat: .pcmFormatFloat32, interleaved: false)
            try file.write(from: buffer)
        } catch {
            delete(name)
            throw error
        }
        return name
    }
}

/// Records a memo: the mic (the dictation session ended first, they can't share it), a level for the waveform, the
/// time. Stop saves it to History at once (so nothing is lost), then transcribes it into the same entry.
@MainActor
final class MemoRecorder: NSObject, ObservableObject {
    static let shared = MemoRecorder()

    /// the recorder sheet is up (History's button, the app icon's menu)
    @Published var presenting = false
    @Published private(set) var recording = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var levels: [Float] = []
    @Published private(set) var problem: String?

    private var recorder: AVAudioRecorder?
    private var file: String?
    private var timer: Timer?

    func start() {
        problem = nil
        let service = DictationService.shared
        guard service.state != .listening && service.state != .finishing else {
            problem = "Stop dictating first, then try again.".localized
            return
        }
        // the dictation session holds the mic: ended first (the memo has it to itself)
        if service.state != .off { service.endSession("memo") }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true)
            try FileManager.default.createDirectory(at: VoiceMemos.dir, withIntermediateDirectories: true)
            let name = "memo-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(4)).m4a"
            let r = try AVAudioRecorder(url: VoiceMemos.url(name), settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ])
            r.isMeteringEnabled = true
            guard r.record() else { throw CocoaError(.fileWriteUnknown) }
            recorder = r
            file = name
            recording = true
            elapsed = 0
            levels = []
            timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
        } catch {
            problem = "Couldn't start recording.".localized
        }
    }

    private func tick() {
        guard let r = recorder, r.isRecording else { return }
        r.updateMeters()
        elapsed = r.currentTime
        // -50 dB (quiet) … 0 dB (loud) as 0…1, as the dictation meter
        let level = max(0, min(1, (r.averagePower(forChannel: 0) + 50) / 50))
        levels.append(level)
        if levels.count > 80 { levels.removeFirst(levels.count - 80) }
    }

    /// Stops and keeps it: in History now, its text when the transcription is done.
    func stop() {
        guard let r = recorder, let name = file else { return }
        let duration = r.currentTime
        r.stop()
        finish()
        presenting = false
        guard duration >= 0.5 else { VoiceMemos.delete(name); return }  // a tap, not a memo
        Task { await Self.keep(name, duration: duration) }
    }

    /// A recording in Documents/Memos into History: listed at once ("Transcribing…"), then its text and
    /// language on device; no words heard: "Voice Memo". Returns the entry's id.
    @discardableResult
    static func keep(_ name: String, duration: TimeInterval, history: HistoryStore = .shared) async -> UUID? {
        history.add("Transcribing…".localized, lang: "", duration: duration, source: .memo, audio: name)
        guard let id = history.items.first(where: { $0.audio == name })?.id else { return nil }
        let result = try? await DictationService.shared.transcribeFile(VoiceMemos.url(name)) { _ in }
        // in paragraphs, where the speaker paused (the words stay as they were heard)
        let text = Paragraphs.format(result?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                                     pauses: result?.pauses ?? [])
        history.setTranscript(id, text: text.isEmpty ? "Voice Memo".localized : text, lang: result?.lang ?? "")
        return id
    }

    /// Stops and throws it away.
    func cancel() {
        recorder?.stop()
        if let name = file { VoiceMemos.delete(name) }
        finish()
        presenting = false
    }

    private func finish() {
        timer?.invalidate(); timer = nil
        recorder = nil
        file = nil
        recording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// The recorder: the time, the voice's waveform, a big stop button; Cancel throws the recording away. Starts
/// recording as it opens.
struct MemoRecorderSheet: View {
    @ObservedObject private var recorder = MemoRecorder.shared

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Spacer()
                Text(Duration.seconds(recorder.elapsed).formatted(.time(pattern: .minuteSecond)))
                    .font(.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                LiveWaveform(levels: recorder.levels, bars: 36, tint: .live)
                    .frame(height: 60)
                    .padding(.horizontal, 24)
                    .opacity(recorder.recording ? 1 : 0.3)
                if let problem = recorder.problem {
                    Text(problem).font(.footnote).foregroundStyle(Color.live).multilineTextAlignment(.center)
                }
                Spacer()
                Button {
                    recorder.recording ? recorder.stop() : recorder.start()
                } label: {
                    ZStack {
                        Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 4).frame(width: 84, height: 84)
                        RoundedRectangle(cornerRadius: recorder.recording ? 8 : 34, style: .continuous)
                            .fill(Color.live)
                            .frame(width: recorder.recording ? 34 : 68, height: recorder.recording ? 34 : 68)
                    }
                    .animation(.spring(response: 0.3, dampingFraction: 0.75), value: recorder.recording)
                }
                .buttonStyle(.plain)
                .accessibilityLabel((recorder.recording ? "Stop and Save" : "Record").localized)
                Text(recorder.recording ? "Tap to stop and save." : "Tap to record.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .padding(.bottom, 12)
            }
            .frame(maxWidth: .infinity)
            .navigationTitle("New Voice Memo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { recorder.cancel() }
                }
            }
            .onAppear { if !recorder.recording { recorder.start() } }
            .interactiveDismissDisabled(recorder.recording)
        }
    }
}
