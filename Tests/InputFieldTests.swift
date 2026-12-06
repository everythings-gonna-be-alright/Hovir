import Foundation
import Testing
import UIKit
@testable import Hovir

/// What kind of field a keyboard dictation went into, from what the field tells the keyboard (iOS never says which
/// app): kept with the entry in History.
struct InputFieldTests {
    @Test func email() {
        #expect(InputField.of(returnKey: .default, keyboard: .emailAddress, content: nil) == .email)
        #expect(InputField.of(returnKey: .next, keyboard: .default, content: .emailAddress) == .email)
    }

    @Test func webAddress() {
        #expect(InputField.of(returnKey: .go, keyboard: .URL, content: nil) == .web)
        #expect(InputField.of(returnKey: .default, keyboard: .default, content: .URL) == .web)
    }

    @Test func search() {
        #expect(InputField.of(returnKey: .search, keyboard: .default, content: nil) == .search)
        #expect(InputField.of(returnKey: .google, keyboard: .default, content: nil) == .search)
        // Safari's address bar: search or address, said as search
        #expect(InputField.of(returnKey: .go, keyboard: .webSearch, content: nil) == .search)
    }

    @Test func message() {
        #expect(InputField.of(returnKey: .send, keyboard: .default, content: nil) == .message)
    }

    /// a field that says nothing about itself (a note, most chat apps): nothing claimed
    @Test func plainFieldSaysNothing() {
        #expect(InputField.of(returnKey: .default, keyboard: .default, content: nil) == nil)
        #expect(InputField.of(returnKey: nil, keyboard: nil, content: nil) == nil)
    }

    /// History saved before fields were kept still opens
    @Test func olderEntriesDecode() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","text":"hi","date":0,"lang":"en","duration":1,"source":"keyboard"}"#
        let d = try JSONDecoder().decode(Dictation.self, from: Data(old.utf8))
        #expect(d.field == nil)
        let q = #"{"text":"hi","lang":"en","date":0,"duration":1}"#
        #expect(try JSONDecoder().decode(QueuedDictation.self, from: Data(q.utf8)).field == nil)
    }

    @Test func keptWithTheEntry() throws {
        var d = Dictation(text: "hi", date: .now, lang: "en", duration: 1, source: .keyboard)
        d.field = .search
        let back = try JSONDecoder().decode(Dictation.self, from: JSONEncoder().encode(d))
        #expect(back.field == .search)
    }
}
