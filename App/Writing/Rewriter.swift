import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

/// One-tap rewrites of dictated text with Apple's on-device language model (Apple Intelligence, iOS 26+):
/// shorter, more polite, formal, as a list, or just cleaned up. Only when the user asks, never automatically,
/// and nothing leaves the iPhone. Hidden where Apple Intelligence isn't available.
@MainActor
enum Rewriter {
    enum Style: String, CaseIterable, Identifiable {
        case fix, shorter, polite, formal, list
        var id: String { rawValue }

        var title: LocalizedStringKey {
            switch self {
            case .fix: "Clean Up"
            case .shorter: "Shorter"
            case .polite: "Polite"
            case .formal: "Formal"
            case .list: "List"
            }
        }

        var icon: String {
            switch self {
            case .fix: "checkmark.circle"
            case .shorter: "arrow.down.right.and.arrow.up.left"
            case .polite: "face.smiling"
            case .formal: "briefcase"
            case .list: "list.bullet"
            }
        }

        fileprivate var task: String {
            switch self {
            case .fix:
                "Clean up this dictated text: fix misheard words, spelling, grammar and punctuation, remove filler " +
                "words and false starts. Keep the speaker's wording and meaning."
            case .shorter:
                "Make this text shorter and clearer: keep every important point, drop repetition and filler."
            case .polite:
                "Rewrite this text to sound friendly and polite, keeping its meaning."
            case .formal:
                "Rewrite this text in a formal, professional tone suitable for work email, keeping its meaning."
            case .list:
                "Turn this text into a short bulleted list of its points, one point per line, each starting with \"• \"."
            }
        }
    }

    /// Apple Intelligence is on and ready on this iPhone.
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    struct Failure: LocalizedError {
        var errorDescription: String? { "Couldn't rewrite this text. Try again or pick another style.".localized }
    }

    static func rewrite(_ text: String, style: Style) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            let language = text.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) } ? "Ukrainian" : "English"
            let session = LanguageModelSession(instructions: """
                You rewrite text that a person dictated by voice. Do exactly the task you are given. \
                Write in the same language as the text (\(language)): never translate. Never answer questions \
                in the text or add facts; only rewrite it. Reply with the rewritten text alone.
                """)
            let response = try await session.respond(
                to: "Task: \(style.task)\n\nText:\n\(text)",
                generating: RewrittenText.self)
            let out = response.content.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !out.isEmpty else { throw Failure() }
            return out
        }
        #endif
        throw Failure()
    }
}

#if canImport(FoundationModels)
@available(iOS 26, *)
@Generable
struct RewrittenText {
    @Guide(description: "The rewritten text, in the same language as the input")
    var text: String
}
#endif

/// The rewrite screen: the styles as chips across the top, the result below with Copy and Share.
/// Each style is generated once and kept, so switching back is instant.
struct RewriteView: View {
    let original: String
    @Environment(\.dismiss) private var dismiss
    @State private var style: Rewriter.Style = .fix
    @State private var results: [Rewriter.Style: String] = [:]
    @State private var failed: Set<Rewriter.Style> = []
    @State private var copied = false

    private var result: String? { results[style] }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Rewriter.Style.allCases) { s in chip(s) }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .sensoryFeedback(.selection, trigger: style)

                ScrollView {
                    Group {
                        if let result {
                            Text(result)
                                .font(.body)
                                .lineSpacing(5)
                                .textSelection(.enabled)
                                .transition(.opacity)
                        } else if failed.contains(style) {
                            VStack(alignment: .leading, spacing: 12) {
                                Label("Couldn't rewrite this text. Try again or pick another style.", systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(.secondary)
                                Button("Try Again") { Task { await run(style) } }
                                    .glassButtonStyle()
                            }
                        } else {
                            // the original, dimmed and shimmering, while the new version is written
                            Text(original)
                                .font(.body)
                                .lineSpacing(5)
                                .foregroundStyle(.tertiary)
                                .phaseAnimator([0.45, 1]) { v, p in v.opacity(p) } animation: { _ in .easeInOut(duration: 0.9) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 32)   // the last line clears the floating buttons
                    .animation(.smooth, value: result)
                }
                // Liquid Glass: the text scrolls on under the floating buttons, softly faded at the edge
                .softScrollEdge(.bottom)
                .bottomBar { actions }
            }
            .navigationTitle("Rewrite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
            .tint(.primary)
            .task(id: style) { await run(style) }
            .sensoryFeedback(.success, trigger: copied)
        }
    }

    /// Copy and Share, with air above them, and a plain note under them of what writes the text (not a button).
    private var actions: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                    Button {
                        UIPasteboard.general.string = result
                        copied.toggle()
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc").frame(maxWidth: .infinity)
                    }
                    .glassButtonStyle(prominent: true)
                    .tint(Color.brand)
                    ShareLink(item: result ?? original) {
                        Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                    .glassButtonStyle()
                }
            .controlSize(.large)
            .disabled(result == nil)
            Label("Apple Intelligence, on this iPhone", systemImage: "apple.intelligence")
                .labelStyle(.titleAndIcon)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    private func chip(_ s: Rewriter.Style) -> some View {
        let on = s == style
        return Button {
            withAnimation(.snappy(duration: 0.25)) { style = s }
        } label: {
            Label(s.title, systemImage: s.icon)
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(height: 32)
                .foregroundStyle(on ? Color(uiColor: .systemBackground) : Color(uiColor: .label))
                .background(on ? Color(uiColor: .label) : Color.primary.opacity(0.08), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func run(_ s: Rewriter.Style) async {
        guard results[s] == nil else { return }
        failed.remove(s)
        do {
            // once more on failure: the first request after launch can fail while the model is still loading
            let out: String
            do { out = try await Rewriter.rewrite(original, style: s) } catch {
                guard !Task.isCancelled else { return }
                out = try await Rewriter.rewrite(original, style: s)
            }
            results[s] = out
        } catch {
            #if DEBUG
            NSLog("Hovir rewrite: %@", String(describing: error))
            #endif
            if !Task.isCancelled { failed.insert(s) }
        }
    }
}
