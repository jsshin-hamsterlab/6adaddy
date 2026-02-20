import ApplicationServices
import Testing
@testable import SixadaddyFnDictation

@Suite("FnKeyMonitor")
struct FnKeyMonitorTests {
    @Test("returns transition on fn press/release and ignores duplicates")
    func detectsTransitionsOnly() {
        let monitor = FnKeyMonitor { _ in }

        let pressed = monitor.nextTransition(for: [.maskSecondaryFn])
        #expect(pressed == true)

        let duplicatePressed = monitor.nextTransition(for: [.maskSecondaryFn])
        #expect(duplicatePressed == nil)

        let released = monitor.nextTransition(for: [])
        #expect(released == false)
    }
}
