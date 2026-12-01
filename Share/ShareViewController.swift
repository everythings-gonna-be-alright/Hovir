import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Share › Hovir. Takes a web link (Listen & Translate) or an audio / video file (transcription), leaves it in
/// the App Group inbox and opens Hovir, which picks it up. Nothing is processed here: an extension has too
/// little memory for the speech and voice models, and the app does it on device anyway.
final class ShareViewController: UIViewController {
    private let status = ShareStatus()

    override func viewDidLoad() {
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
        var saved = false
        for provider in providers where !saved {
            // a file first (a video shared from Photos also carries a link-like type), then a web link
            if let type = [UTType.movie, .audio].first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) }) {
                saved = await saveFile(provider, type: type, to: inbox)
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                      let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL,
                      !url.isFileURL {
                saved = (try? inbox.put(link: url)) != nil
            } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
                      let url = try? await provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier) as? URL {
                // a file the system doesn't type as audio (some apps send .ogg / .opus as plain data)
                saved = (try? inbox.put(file: url)) != nil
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
                Text("Hovir can open web pages, audio and video.").font(.headline).multilineTextAlignment(.center)
                Button("Done", action: close).buttonStyle(.bordered)
            }
        }
        .padding(28)
        .frame(maxWidth: 320)
        .background(.regularMaterial, in: .rect(cornerRadius: 28))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
