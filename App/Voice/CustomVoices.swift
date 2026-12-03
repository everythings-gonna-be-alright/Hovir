import Foundation

/// A Supertonic voice style (a .json of two tensors, style_ttl and style_dp: a speaker for the Natural Voice
/// model), checked before it's used: both parts, their data matching their dims, the dims the installed model's
/// own, finite and sane values, a small file.
enum VoiceStyleFile {
    struct Failure: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }

    struct Shape: Equatable {
        let ttl: [Int]
        let dp: [Int]
    }

    /// the built-in styles are ~150 KB
    static let maxBytes = 2_000_000

    /// The dims a style file says its two tensors have.
    static func shape(of data: Data) throws -> Shape {
        let json = try object(data)
        return Shape(ttl: try dims(json, "style_ttl"), dp: try dims(json, "style_dp"))
    }

    /// Throws unless `data` is a style the model with these shapes can use.
    static func validate(_ data: Data, like model: Shape) throws {
        guard data.count <= maxBytes else { throw Failure(reason: "This file is too large for a voice style.".localized) }
        let json = try object(data)
        for (key, want) in [("style_ttl", model.ttl), ("style_dp", model.dp)] {
            guard try dims(json, key) == want else {
                throw Failure(reason: "This voice style doesn't fit the Natural Voice model.".localized)
            }
            var count = 0
            var sane = true
            func walk(_ v: Any) {
                if let a = v as? [Any] { a.forEach(walk) }
                else if let n = v as? NSNumber { count += 1; let f = n.doubleValue; if !f.isFinite || abs(f) > 1000 { sane = false } }
                else { sane = false }
            }
            walk((json[key] as? [String: Any])?["data"] as Any)
            guard sane, count == want.reduce(1, *) else { throw notAStyle }
        }
    }

    private static var notAStyle: Failure { Failure(reason: "This isn't a Supertonic voice style.".localized) }

    private static func object(_ data: Data) throws -> [String: Any] {
        guard data.count <= maxBytes else { throw Failure(reason: "This file is too large for a voice style.".localized) }
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw notAStyle }
        return json
    }

    private static func dims(_ json: [String: Any], _ key: String) throws -> [Int] {
        guard let t = json[key] as? [String: Any], let d = t["dims"] as? [NSNumber], !d.isEmpty, t["data"] != nil else {
            throw notAStyle
        }
        return d.map(\.intValue)
    }
}

/// The voice styles the user added (Settings › Voice › Your Voices): kept with the Natural Voice model, in its
/// voice_styles folder as custom-….json (the engine reads them like its own), named in custom-voices.json.
/// Deleting the Natural Voice takes them with it.
@MainActor
final class CustomVoices: ObservableObject {
    static let shared = CustomVoices()

    struct Voice: Codable, Identifiable, Hashable {
        let id: String
        var name: String
    }

    @Published private(set) var list: [Voice] = CustomVoices.stored()

    private nonisolated static var listURL: URL { NaturalVoice.dir.appendingPathComponent("custom-voices.json") }
    private nonisolated static func file(_ id: String) -> URL {
        NaturalVoice.dir.appendingPathComponent("voice_styles/\(id).json")
    }

    /// what's on disk (nothing once the Natural Voice is deleted: the folder goes)
    nonisolated static func stored() -> [Voice] {
        guard let data = try? Data(contentsOf: listURL), let list = try? JSONDecoder().decode([Voice].self, from: data) else { return [] }
        return list.filter { FileManager.default.fileExists(atPath: file($0.id).path) }
    }

    func reload() { list = Self.stored() }

    /// Adds the style at `url` (from Files) as `name`, after checking it against a built-in style's shape.
    func add(_ url: URL, name: String) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let reference = try Data(contentsOf: Self.file("M1"))
        try VoiceStyleFile.validate(data, like: try VoiceStyleFile.shape(of: reference))
        let id = "custom-" + UUID().uuidString.prefix(8).lowercased()
        try data.write(to: Self.file(id), options: .atomic)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        list.append(Voice(id: id, name: trimmed.isEmpty ? url.deletingPathExtension().lastPathComponent : trimmed))
        save()
    }

    func remove(_ v: Voice) {
        try? FileManager.default.removeItem(at: Self.file(v.id))
        list.removeAll { $0.id == v.id }
        save()
        // reading with it: back to the default voice
        if NaturalVoice.shared.voice == v.id { NaturalVoice.shared.voice = "M5" }
    }

    private func save() {
        try? JSONEncoder().encode(list).write(to: Self.listURL, options: .atomic)
    }
}
