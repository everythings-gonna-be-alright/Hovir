#if DEBUG
import AVFoundation

/// DEBUG: what happens to the audio session (route changes, interruptions, whether another app is playing) with
/// timestamps, to see what stops the user's music. Documents/audio-session.log (xcrun devicectl device copy from …).
enum AudioSessionLog {
    private static let lock = NSLock()
    private static var started = false

    static func start() {
        lock.lock()
        let first = !started
        started = true
        lock.unlock()  // before write, which takes the lock too (NSLock isn't recursive: it hung the launch)
        guard first else { return }
        let nc = NotificationCenter.default
        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil) { note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            let old = note.userInfo?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription
            write("route change \(reason.map(name) ?? "?"): \(old.map(describe) ?? "?") → \(describe(AVAudioSession.sharedInstance().currentRoute))")
        }
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            write("interruption \(type == 1 ? "began" : "ended") \(note.userInfo ?? [:])")
        }
        nc.addObserver(forName: AVAudioSession.silenceSecondaryAudioHintNotification, object: nil, queue: nil) { note in
            write("silence hint \(note.userInfo ?? [:])")
        }
        write("launch")
    }

    /// One line, with the session's state now.
    static func note(_ what: String) { write(what) }

    private static func write(_ what: String) {
        let s = AVAudioSession.sharedInstance()
        let line = String(format: "%.3f %@ | %@ %@ other playing %d, silence hint %d, route %@\n",
                          Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000), what, s.category.rawValue,
                          String(describing: s.categoryOptions.rawValue), s.isOtherAudioPlaying ? 1 : 0,
                          s.secondaryAudioShouldBeSilencedHint ? 1 : 0, describe(s.currentRoute))
        NSLog("Hovir audiolog %@", line)
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("audio-session.log")
        lock.lock(); defer { lock.unlock() }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }

    private static func describe(_ r: AVAudioSessionRouteDescription) -> String {
        "in [" + r.inputs.map { "\($0.portType.rawValue):\($0.portName)" }.joined(separator: ",") + "] out ["
            + r.outputs.map { "\($0.portType.rawValue):\($0.portName)" }.joined(separator: ",") + "]"
    }

    private static func name(_ r: AVAudioSession.RouteChangeReason) -> String {
        switch r {
        case .newDeviceAvailable: "new device"
        case .oldDeviceUnavailable: "old device gone"
        case .categoryChange: "category change"
        case .override: "override"
        case .wakeFromSleep: "wake"
        case .noSuitableRouteForCategory: "no route"
        case .routeConfigurationChange: "configuration"
        default: "unknown \(r.rawValue)"
        }
    }
}
#endif
