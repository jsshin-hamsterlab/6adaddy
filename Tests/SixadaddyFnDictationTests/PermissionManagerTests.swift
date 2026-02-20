import Testing
@testable import SixadaddyFnDictation

@Suite("PermissionSnapshot")
struct PermissionManagerTests {
    @Test("missingKinds returns all denied permissions")
    func missingKinds() {
        let snapshot = PermissionSnapshot(microphone: false, accessibility: true, inputMonitoring: false)
        #expect(snapshot.missingKinds == [.microphone, .inputMonitoring])
        #expect(snapshot.allGranted == false)
    }

    @Test("allGranted true when every permission granted")
    func allGranted() {
        let snapshot = PermissionSnapshot(microphone: true, accessibility: true, inputMonitoring: true)
        #expect(snapshot.allGranted == true)
        #expect(snapshot.missingKinds.isEmpty)
    }
}
