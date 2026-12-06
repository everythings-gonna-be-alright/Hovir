import SwiftUI

/// Voices downloading in the background (started in the welcome tour, then left): a small Liquid Glass capsule
/// at the top of the app with the overall progress, and a reminder to keep the app open (closing it stops the
/// download). Tapping it opens Settings, where each voice shows its own. A failed download says so here too:
/// tapping tries again, × hides it.
struct DownloadIsland: View {
    @ObservedObject private var natural = NaturalVoice.shared
    @ObservedObject private var holos = HolosVoice.shared
    @ObservedObject private var kokoro = KokoroVoice.shared
    var open: () -> Void
    /// the failure the user closed (shown again only if a new one comes)
    @State private var dismissed = false

    enum Phase: Equatable { case downloading(Double), failed }

    /// Downloading: the progress of everything downloading, weighted by size. Else a failed download. Else nil.
    static func state(natural: NaturalVoice.Status, holos: HolosVoice.Status, kokoro: KokoroVoice.Status = .notInstalled) -> Phase? {
        var parts: [(Double, Double)] = []
        if case .downloading(let p) = natural { parts.append((p, Double(NaturalVoice.downloadMB))) }
        if case .downloading(let p) = holos { parts.append((p, Double(HolosVoice.downloadMB))) }
        if case .downloading(let p) = kokoro { parts.append((p, Double(KokoroVoice.downloadMB))) }
        if !parts.isEmpty {
            return .downloading(parts.reduce(0) { $0 + $1.0 * $1.1 } / parts.reduce(0) { $0 + $1.1 })
        }
        if case .failed = natural { return .failed }
        if case .failed = holos { return .failed }
        if case .failed = kokoro { return .failed }
        return nil
    }

    private var state: Phase? { Self.state(natural: natural.status, holos: holos.status, kokoro: kokoro.status) }

    var body: some View {
        Group {
            switch state {
            case .downloading(let p): downloading(p)
            case .failed where !dismissed: failed
            default: EmptyView()
            }
        }
        .transition(.move(edge: .top).combined(with: .opacity))
        .animation(.smooth, value: state)
        .onChange(of: state) { _, new in if new != .failed { dismissed = false } }
    }

    private func downloading(_ p: Double) -> some View {
        Button(action: open) {
            HStack(spacing: 8) {
                ZStack {
                    Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 2.5)
                    Circle().trim(from: 0, to: p)
                        .stroke(Color.primary, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))  // black / white, not blue
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "arrow.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Color.primary)
                }
                .frame(width: 18, height: 18)
                Text("Voices")
                    .font(.footnote.weight(.semibold))
                Text(verbatim: "\(Int(p * 100))%")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                // the download stops when the app is closed: say so while it runs
                Text("· Keep Hovir open")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .padding(.leading, 8)
            .padding(.trailing, 12)
            .island()
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(String(format: "Downloading voices, %lld%%. Keep Hovir open.".localized, Int(p * 100)))
        .accessibilityHint("Opens Settings")
    }

    private var failed: some View {
        HStack(spacing: 6) {
            Button(action: retry) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.orange)
                    Text("Voices didn't download")
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                    Text("Try Again")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.brand)
                }
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Voices didn't download")
            .accessibilityHint("Tries again")
            Button { dismissed = true } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .island()
    }

    /// Again, whichever failed (the Ukrainian voice keeps the choices made when it was first downloaded).
    private func retry() {
        if case .failed = natural.status { natural.download() }
        if case .failed = holos.status { holos.download() }
        if case .failed = kokoro.status { kokoro.download() }
    }
}

private extension View {
    /// The capsule: Liquid Glass on a solid backing (it sits over the wordmark, which mustn't show through).
    func island() -> some View {
        frame(height: 32)
            .background(Capsule().fill(Color(uiColor: .systemBackground).opacity(0.96)))
            .glass(in: .capsule, interactive: true)
    }
}
