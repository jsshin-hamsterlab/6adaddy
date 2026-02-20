import Foundation
import Testing
@testable import SixadaddyFnDictation

@Suite("AppStateMachine")
struct StateMachineTests {
    @Test("idle -> recording -> transcribing -> inserting -> idle")
    func fullHappyPathTransition() {
        var phase: AppPhase = .idle
        let now = Date()
        let audio = URL(fileURLWithPath: "/tmp/sample.wav")

        phase = AppStateMachine.reduce(current: phase, event: .recordingStarted(now))
        #expect(phase == .recording(startedAt: now))

        phase = AppStateMachine.reduce(current: phase, event: .recordingFinished(audio))
        #expect(phase == .transcribing(audioURL: audio))

        phase = AppStateMachine.reduce(current: phase, event: .transcriptionReady("안녕하세요"))
        #expect(phase == .inserting(text: "안녕하세요"))

        phase = AppStateMachine.reduce(current: phase, event: .insertionSucceeded)
        #expect(phase == .idle)
    }

    @Test("permission missing maps to error phase")
    func permissionErrorTransition() {
        let phase = AppStateMachine.reduce(current: .idle, event: .permissionsMissing(.inputMonitoring))
        #expect(phase == .error(.permissionDenied(.inputMonitoring)))
    }
}
