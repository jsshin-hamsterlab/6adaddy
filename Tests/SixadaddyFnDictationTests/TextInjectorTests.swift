import Foundation
import Testing
@testable import SixadaddyFnDictation

@Suite("TextInjector")
struct TextInjectorTests {
    @Test("applyInsertion replaces selected range and updates cursor")
    func applyInsertion() {
        let result = TextInjector.applyInsertion(
            original: "hello world",
            insertion: "6adaddy",
            selectedRange: CFRange(location: 6, length: 5)
        )

        #expect(result?.newValue == "hello 6adaddy")
        #expect(result?.newCursorLocation == 13)
    }

    @Test("applyInsertion returns nil for invalid range")
    func invalidRange() {
        let result = TextInjector.applyInsertion(
            original: "abc",
            insertion: "x",
            selectedRange: CFRange(location: 5, length: 1)
        )

        #expect(result == nil)
    }

    @Test("applyInsertion returns nil for negative location")
    func negativeRange() {
        let result = TextInjector.applyInsertion(
            original: "abc",
            insertion: "x",
            selectedRange: CFRange(location: -1, length: 0)
        )

        #expect(result == nil)
    }
}
