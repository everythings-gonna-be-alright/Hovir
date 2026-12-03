import Foundation
import Testing
@testable import Hovir

/// Importing a Supertonic voice style: only a file of the model's own shape gets in.
struct VoiceStyleTests {
    /// a style file as Supertonic writes it: each tensor's dims and its data nested to match
    private func style(ttl: [Int] = [1, 2, 3], dp: [Int] = [1, 2, 2], value: Double = 0.1,
                       drop: String? = nil, extra: Int = 0) -> Data {
        func nested(_ dims: [Int]) -> Any {
            guard let first = dims.first else { return value }
            return (0..<first).map { _ in nested(Array(dims.dropFirst())) }
        }
        var json: [String: Any] = [
            "style_ttl": ["dims": ttl, "data": nested(ttl)],
            "style_dp": ["dims": dp, "data": nested(dp) as Any],
            "metadata": ["source": "test"],
        ]
        if extra > 0, var t = json["style_ttl"] as? [String: Any], var outer = t["data"] as? [Any] {
            outer.append(contentsOf: Array(repeating: [[value]], count: extra))
            t["data"] = outer
            json["style_ttl"] = t
        }
        if let drop { json[drop] = nil }
        return try! JSONSerialization.data(withJSONObject: json)
    }

    private let shape = VoiceStyleFile.Shape(ttl: [1, 2, 3], dp: [1, 2, 2])

    @Test func readsItsShape() throws {
        #expect(try VoiceStyleFile.shape(of: style()) == shape)
    }

    @Test func acceptsTheModelsShape() throws {
        try VoiceStyleFile.validate(style(), like: shape)
    }

    @Test func refusesAnotherShape() {
        // a style for another model (other sizes) would fail, or sound wrong, inside ours
        #expect(throws: VoiceStyleFile.Failure.self) { try VoiceStyleFile.validate(style(ttl: [1, 3, 3]), like: shape) }
        #expect(throws: VoiceStyleFile.Failure.self) { try VoiceStyleFile.validate(style(dp: [1, 2, 4]), like: shape) }
    }

    @Test func refusesAMissingPart() {
        #expect(throws: VoiceStyleFile.Failure.self) { try VoiceStyleFile.validate(style(drop: "style_dp"), like: shape) }
        #expect(throws: VoiceStyleFile.Failure.self) { try VoiceStyleFile.validate(style(drop: "style_ttl"), like: shape) }
    }

    @Test func refusesDataThatDoesntMatchItsDims() {
        #expect(throws: VoiceStyleFile.Failure.self) { try VoiceStyleFile.validate(style(extra: 1), like: shape) }
    }

    @Test func refusesNonsenseValues() {
        #expect(throws: VoiceStyleFile.Failure.self) { try VoiceStyleFile.validate(style(value: 1e9), like: shape) }
    }

    @Test func refusesWhatIsntAStyle() {
        #expect(throws: VoiceStyleFile.Failure.self) { try VoiceStyleFile.validate(Data("hello".utf8), like: shape) }
        #expect(throws: VoiceStyleFile.Failure.self) { try VoiceStyleFile.validate(Data("[1,2]".utf8), like: shape) }
    }

    @Test func refusesAHugeFile() {
        let big = Data(count: VoiceStyleFile.maxBytes + 1)
        #expect(throws: VoiceStyleFile.Failure.self) { try VoiceStyleFile.validate(big, like: shape) }
    }
}
