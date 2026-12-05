// Stressed Ukrainian lines (stdin) -> the app's IPA (stdout), one per line: UkrainianIPA.swift compiled alone.
// swiftc -O ../../App/Voice/Holos/UkrainianIPA.swift phonemize.swift -o /tmp/phonemize
@main enum Phonemize {
    static func main() {
        while let line = readLine() { print(UkrainianIPA.transcribe(line)) }
    }
}
