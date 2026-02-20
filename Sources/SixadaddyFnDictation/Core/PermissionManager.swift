import AVFoundation
import AppKit
import ApplicationServices
import Combine
import Foundation

@MainActor
public final class PermissionManager: ObservableObject {
    @Published public private(set) var snapshot: PermissionSnapshot = .empty

    public init() {
        refresh()
    }

    public func refresh() {
        snapshot = PermissionSnapshot(
            microphone: Self.microphoneGranted,
            accessibility: Self.accessibilityGranted(prompt: false),
            inputMonitoring: FnKeyMonitor.canCreateEventTap()
        )
    }

    public func requestAndPromptAll() async {
        _ = await requestMicrophoneIfNeeded()
        _ = Self.accessibilityGranted(prompt: true)
        refresh()
    }

    public func requestMicrophoneIfNeeded() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            refresh()
            return true
        case .notDetermined:
            let granted = await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    continuation.resume(returning: granted)
                }
            }
            refresh()
            return granted
        case .restricted, .denied:
            refresh()
            return false
        @unknown default:
            refresh()
            return false
        }
    }

    public func openPrivacySettings() {
        openPrivacySettings(for: nil)
    }

    public func openPrivacySettings(for kind: PermissionKind?) {
        let urlString: String
        switch kind {
        case .some(.accessibility):
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        case .some(.inputMonitoring):
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        case .some(.microphone):
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        case .none:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy"
        }

        guard let url = URL(string: urlString) else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private static var microphoneGranted: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    private static func accessibilityGranted(prompt: Bool) -> Bool {
        let options: CFDictionary? = if prompt {
            ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        } else {
            nil
        }
        return AXIsProcessTrustedWithOptions(options)
    }
}
