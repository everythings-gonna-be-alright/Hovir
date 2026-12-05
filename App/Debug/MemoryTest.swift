#if DEBUG
import UIKit

/// Debug launch switches for MemoryRelief:
/// - HOVIR_MEMORY_WARNING=<seconds>: a real memory warning from UIKit after that long (the Simulator's Debug › Simulate
///   Memory Warning, without the Simulator app; works on a device too).
/// - HOVIR_MEMORY_TEST=1: reads a Ukrainian line, has UIKit warn about memory, reads again, and logs ("Hovir memtest")
///   the footprint (what iOS judges an app by) at each step and whether the voice loaded again.
enum MemoryTest {
    /// The app's memory footprint in MB (phys_footprint: what iOS's memory limit counts).
    static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return r == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
    }

    /// UIKit's own memory warning (what the Simulator's menu triggers): the notification and UIKit's cache purges.
    @MainActor static func warn() {
        let sel = NSSelectorFromString("_performMemoryWarning")
        if UIApplication.shared.responds(to: sel) { UIApplication.shared.perform(sel) }
        else { NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: UIApplication.shared) }
    }

    @MainActor static func run() async {
        let env = ProcessInfo.processInfo.environment
        if let s = env["HOVIR_MEMORY_WARNING"].flatMap(Double.init) {
            try? await Task.sleep(for: .seconds(s))
            warn()
        }
        guard env["HOVIR_MEMORY_TEST"] != nil else { return }
        func log(_ s: String) { NSLog("Hovir memtest: %@ (footprint %d MB)", s, footprint()) }
        try? await Task.sleep(for: .seconds(2))
        log("start")
        for round in 1...2 {
            var sawLoading = false, sawSpeaking = false, peak = 0
            let t0 = Date()
            Speaker.shared.speak("Привіт. Це перевірка голосу після попередження про пам'ять.", lang: "uk")
            while Date().timeIntervalSince(t0) < 60 {
                try? await Task.sleep(for: .milliseconds(50))
                sawLoading = sawLoading || HolosVoice.shared.loading
                sawSpeaking = sawSpeaking || Speaker.shared.phase == .speaking
                peak = max(peak, footprint())
                if Speaker.shared.phase == .idle { break }
            }
            log(String(format: "read %d done in %.1f s: voice loaded %@, audio played %@, peak %d MB", round,
                       Date().timeIntervalSince(t0), sawLoading ? "yes" : "no", sawSpeaking ? "yes" : "no", peak))
            guard round == 1 else { break }
            warn()
            try? await Task.sleep(for: .seconds(2))
            log("after the memory warning")
        }
    }
}
#endif
