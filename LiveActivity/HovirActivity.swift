import ActivityKit

/// Live Activity shown while a Hovir session holds the mic (Lock Screen + Dynamic Island).
/// Also what lets StartSessionIntent record from the background: iOS requires one to be running.
struct HovirActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var listening: Bool
    }
}
