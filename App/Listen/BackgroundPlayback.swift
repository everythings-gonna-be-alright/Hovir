import AVFoundation
import MediaPlayer

/// Keeps Listen & Translate reading with the screen locked, and puts it on the Lock Screen.
///
/// While a page is being read the app holds a playback audio session and plays silence underneath the voice:
/// between paragraphs (while the next one is translated and synthesized) nothing else is playing, and iOS
/// would suspend an app that has gone quiet. The dictation side is told to leave the session alone meanwhile
/// (it releases or re-warms it when the app goes to the background or comes back).
@MainActor
final class BackgroundPlayback {
    static let shared = BackgroundPlayback()

    private var engine = AVAudioEngine()

    private init() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.mediaServicesWereReset() } }
    }

    /// iOS's audio service restarted: the silence engine is orphaned and the session is back to its defaults. Made
    /// again at once while the player is open (or the app would be suspended mid-article with the screen locked).
    private func mediaServicesWereReset() {
        engine.stop()
        engine = AVAudioEngine()
        silence = nil
        guard active, let controls else { return }
        active = false
        begin(controls)
    }
    private var silence: AVAudioSourceNode?
    private(set) var active = false

    /// What the Lock Screen's buttons do.
    struct Controls {
        var play: () -> Void
        var pause: () -> Void
        var next: () -> Void
        var previous: () -> Void
    }

    private var controls: Controls?

    func begin(_ controls: Controls) {
        self.controls = controls
        DictationService.playbackHold = true
        // a session kept open for the keyboard (Keep Music Playing) gives way: reading owns the audio session
        if DictationService.shared.state == .idle { DictationService.shared.endSession("reading aloud") }
        Speaker.shared.useAppAudioSession(true)
        if !active {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .spokenAudio)
            try? session.setActive(true)
            if silence == nil {
                // zeros, at the mixer's own format: inaudible, but the app counts as playing
                let node = AVAudioSourceNode { _, _, _, buffers in
                    for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
                        if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
                    }
                    return noErr
                }
                engine.attach(node)
                engine.connect(node, to: engine.mainMixerNode, format: nil)
                silence = node
            }
            try? engine.start()
            active = true
        }
        bind(controls)
    }

    /// The app is leaving the foreground while reading: the natural voice moves to the CPU (GPU work is refused
    /// in the background). Done at "inactive", before the lock completes, so no line fails mid-way.
    func leavingForeground() {
        guard active else { return }
        NaturalVoice.shared.useCPU(true)
    }

    func end() {
        engine.stop()
        active = false
        DictationService.playbackHold = false
        Speaker.shared.useAppAudioSession(false)
        NaturalVoice.shared.useCPU(false)   // back to the GPU: faster, for whatever is spoken next
        let center = MPRemoteCommandCenter.shared()
        for command in [center.playCommand, center.pauseCommand, center.togglePlayPauseCommand,
                        center.nextTrackCommand, center.previousTrackCommand] {
            command.removeTarget(nil)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    /// The Lock Screen card: the article's title, the site, and whether it's reading.
    func show(title: String, site: String?, playing: Bool, progress: Double) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyPlaybackProgress: progress,
        ]
        if let site { info[MPMediaItemPropertyArtist] = site }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = playing ? .playing : .paused
    }

    private func bind(_ controls: Controls) {
        let center = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping () -> Void) {
            command.removeTarget(nil)
            command.isEnabled = true
            command.addTarget { _ in action(); return .success }
        }
        on(center.playCommand, controls.play)
        on(center.pauseCommand, controls.pause)
        on(center.togglePlayPauseCommand) {
            MPNowPlayingInfoCenter.default().playbackState == .playing ? controls.pause() : controls.play()
        }
        on(center.nextTrackCommand, controls.next)
        on(center.previousTrackCommand, controls.previous)
    }
}
