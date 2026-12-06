import SwiftUI
import UniformTypeIdentifiers

/// Voice messages, recordings and videos from other apps (Share › Hovir, or Open in Hovir from Files) and from
/// History's import button: transcribed on this iPhone, shown in a sheet and saved to History.
@MainActor
final class FileTranscriber: ObservableObject {
    static let shared = FileTranscriber()

    enum Phase: Equatable {
        case working(Double)
        case done(Dictation)
        case failed(String)
    }

    /// nil: no sheet
    @Published var phase: Phase?
    @Published private(set) var name = ""

    var isWorking: Bool { if case .working = phase { true } else { false } }

    /// The file types offered in History's import picker.
    static let types: [UTType] = [.audio, .mpeg4Audio, .mp3, .wav, .aiff, .movie, .mpeg4Movie, .quickTimeMovie] +
        ["org.xiph.ogg-audio", "org.xiph.opus"].compactMap { UTType($0) }

    func open(_ url: URL) {
        guard !isWorking else { return }
        // our own copy: a Files pick is security-scoped, a shared file sits in Documents/Inbox
        let scoped = url.startAccessingSecurityScopedResource()
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(url.pathExtension)
        do {
            try FileManager.default.copyItem(at: url, to: copy)
        } catch {
            if scoped { url.stopAccessingSecurityScopedResource() }
            phase = .failed("Couldn't open this file.".localized)
            return
        }
        if scoped { url.stopAccessingSecurityScopedResource() }
        if url.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: url) }

        name = url.deletingPathExtension().lastPathComponent
        phase = .working(0)
        let started = Date()
        Task {
            defer { try? FileManager.default.removeItem(at: copy) }
            do {
                let t = try await DictationService.shared.transcribeFile(copy) { [weak self] p in
                    if self?.isWorking == true { self?.phase = .working(p) }
                }
                let text = t.text.trimmingCharacters(in: .whitespacesAndNewlines)
                #if DEBUG
                NSLog("Hovir transcribe: %@ %.0fs audio in %.1fs, %d chars, lang %@", name, t.duration,
                      Date().timeIntervalSince(started), text.count, t.lang)
                #endif
                guard !text.isEmpty else {
                    phase = .failed("No speech found in this recording.".localized)
                    return
                }
                let item = Dictation(text: text, date: Date(), lang: t.lang, duration: t.duration, source: .file)
                if UserDefaults.standard.object(forKey: "saveHistory") as? Bool ?? true {
                    HistoryStore.shared.add(text, lang: t.lang, duration: t.duration, source: .file)
                }
                phase = .done(item)
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }
}

/// The transcription sheet: progress while it runs, then the text with Copy, Share and Rewrite.
struct TranscribeSheet: View {
    @ObservedObject var transcriber = FileTranscriber.shared
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var rewriting = false

    var body: some View {
        NavigationStack {
            Group {
                switch transcriber.phase {
                case .working(let p):
                    working(p: p)
                case nil:
                    working(p: 0)
                case .done(let item):
                    done(item)
                case .failed(let message):
                    ContentUnavailableView {
                        Label("Couldn't Transcribe", systemImage: "waveform.slash")
                    } description: {
                        Text(message)
                    }
                }
            }
            .navigationTitle(transcriber.name.isEmpty ? "Audio".localized : transcriber.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !transcriber.isWorking {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { dismiss() }.fontWeight(.semibold)
                    }
                }
            }
            .tint(.primary)
        }
        .interactiveDismissDisabled(transcriber.isWorking)
        .sheet(isPresented: $rewriting) {
            if case .done(let item) = transcriber.phase { RewriteView(original: item.text) }
        }
        .sensoryFeedback(.success, trigger: copied)
    }

    private func working(p: Double) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "waveform")
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(Color.brand)
                .symbolEffect(.variableColor.iterative, isActive: true)
            Text("Transcribing…")
                .font(.title3.weight(.semibold))
            ProgressView(value: p)
                .tint(Color.brand)
                .frame(maxWidth: 240)
            Text("On this iPhone. Nothing is uploaded.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func done(_ item: Dictation) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text([item.lang.isEmpty ? nil : Bridge.shortName(item.lang),
                          Duration.seconds(item.duration).formatted(.units(allowed: [.minutes, .seconds], width: .narrow))]
                        .compactMap { $0 }.joined(separator: "  ·  "))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(item.text)
                        .font(.system(.title3, design: .rounded, weight: .medium))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
                .readableColumn()
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Button {
                        UIPasteboard.general.string = item.text
                        copied.toggle()
                    } label: {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .glassButtonStyle(prominent: true)
                    .tint(Color.brand)  // a blue fill with a white label (the sheet's white tint left it blank)
                    ShareLink(item: item.text) {
                        Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                    .glassButtonStyle()
                }
                if Rewriter.isAvailable {
                    Button { rewriting = true } label: {
                        Label("Rewrite with Apple Intelligence", systemImage: "wand.and.stars").frame(maxWidth: .infinity)
                    }
                    .glassButtonStyle()
                }
            }
            .lineLimit(1)
            .labelStyle(.titleAndIcon)
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
    }
}

/// Routes what the Share extension left in the inbox: files to the transcriber, web links and text to Listen.
@MainActor
final class Incoming: ObservableObject {
    static let shared = Incoming()


    /// Called when the app comes forward and when the extension opens hovir://inbox.
    func takeInbox() {
        guard let inbox = SharedInbox.shared else { return }
        for item in inbox.take() {
            switch item {
            // to Listen: played now, or queued while something is being read; either way the player comes up
            // (also from the mini player), so the share visibly lands somewhere
            case .link(let url):
                ListeningQueue.shared.add(.page(url))
                NowPlaying.shared.expanded = true
            case .text(let text):
                ListeningQueue.shared.add(.text(text))
                NowPlaying.shared.expanded = true
            case .file(let url):
                FileTranscriber.shared.open(url)       // works on its own copy
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}
