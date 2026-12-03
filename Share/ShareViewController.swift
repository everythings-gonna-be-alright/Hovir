import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Share › Hovir. Takes a web link or selected text (Listen & Translate) or an audio / video file (transcription), leaves it in
/// the App Group inbox and opens Hovir, which picks it up. Nothing is processed here: an extension has too
/// little memory for the speech and voice models, and the app does it on device anyway.
final class ShareViewController: UIViewController {
    private let status = ShareStatus()

    override func viewDidLoad() {
        AppLanguage.apply()  // Russian phone: Ukrainian
        super.viewDidLoad()
        let host = UIHostingController(rootView: ShareCard(status: status) { [weak self] in self?.done() })
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        host.didMove(toParent: self)
        Task { await receive() }
    }

    private func receive() async {
        guard let inbox = SharedInbox.shared else { return status.fail() }
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        // what's shared, in order of preference across all attachments: a file (a video from Photos also
        // carries a link-like type), then a web link (Safari's page share also carries its title as text),
        // then text selected in any app
        var saved = false
        for provider in providers where !saved {
            if let type = [UTType.movie, .audio].first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) }) {
                saved = await saveFile(provider, type: type, to: inbox)
            }
        }
        for provider in providers where !saved && provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL {
                if url.isFileURL {
                    // a file the system doesn't type as audio (some apps send .ogg / .opus as plain data)
                    saved = (try? inbox.put(file: url)) != nil
                } else {
                    saved = (try? inbox.put(link: url)) != nil
                }
            }
        }
        for provider in providers where !saved && provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            let item = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier)
            let text = (item as? String) ?? (item as? Data).flatMap { String(data: $0, encoding: .utf8) }
                ?? (item as? URL).flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            // a bare link shared as text (some apps do): a web page to listen to
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let url = URL(string: trimmed), let scheme = url.scheme, ["http", "https"].contains(scheme), !trimmed.contains(" ") {
                saved = (try? inbox.put(link: url)) != nil
            } else {
                saved = (try? inbox.put(text: text)) != nil
            }
        }
        guard saved else { return status.fail() }
        if openHovir() {
            // finish at once, in the same turn: once Hovir is in front this extension is suspended, and a
            // delayed finish (even 0.3 s) ran seconds later and brought the sharing app (Safari) back on top
            // of Hovir mid-reading
            done()
        } else {
            status.savedOnly()
        }
    }

    /// The provider's file exists only inside the callback: copied into the inbox there.
    private func saveFile(_ provider: NSItemProvider, type: UTType, to inbox: SharedInbox) async -> Bool {
        await withCheckedContinuation { cont in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                cont.resume(returning: url.map { (try? inbox.put(file: $0)) != nil } ?? false)
            }
        }
    }

    /// Opens hovir://inbox through the responder chain: extensions get no UIApplication.shared, so the
    /// application object is found by walking up from this controller.
    private func openHovir() -> Bool {
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        guard let appClass = NSClassFromString("UIApplication") else { return false }
        var responder: UIResponder? = self
        while let r = responder {
            if r.isKind(of: appClass), r.responds(to: selector) {
                typealias Open = @convention(c) (NSObject, Selector, URL, NSDictionary, Any?) -> Void
                unsafeBitCast(r.method(for: selector), to: Open.self)(r, selector, SharedInbox.openURL, NSDictionary(), nil)
                return true
            }
            responder = r.next
        }
        return false
    }

    private func done() {
        extensionContext?.completeRequest(returningItems: nil)
    }
}

@MainActor
final class ShareStatus: ObservableObject {
    enum Phase { case opening, savedOnly, failed }
    @Published var phase: Phase = .opening
    func fail() { phase = .failed }
    func savedOnly() { phase = .savedOnly }
}

/// The little card shown while Hovir opens (or, if it can't, what to do next).
private struct ShareCard: View {
    @ObservedObject var status: ShareStatus
    let close: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            switch status.phase {
            case .opening:
                ProgressView().controlSize(.large)
                Text("Opening Hovir…").font(.headline)
            case .savedOnly:
                Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(.green)
                Text("Saved. Open Hovir to continue.").font(.headline).multilineTextAlignment(.center)
                Button("Done", action: close).buttonStyle(.borderedProminent)
            case .failed:
                Image(systemName: "exclamationmark.circle").font(.largeTitle).foregroundStyle(.secondary)
                Text("Hovir can open web pages, text, audio and video.").font(.headline).multilineTextAlignment(.center)
                Button("Done", action: close).buttonStyle(.bordered)
            }
        }
        .padding(28)
        .frame(maxWidth: 320)
        .background(.regularMaterial, in: .rect(cornerRadius: 28))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
