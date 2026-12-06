import SwiftUI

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
                    .readableColumn()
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
