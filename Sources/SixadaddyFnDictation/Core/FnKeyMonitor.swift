import AppKit
import ApplicationServices
import Foundation

public final class FnKeyMonitor {
    public enum MonitorError: Error {
        case eventTapUnavailable
    }

    public typealias FnStateHandler = (Bool) -> Void

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private(set) var isRunning = false
    private var isFnPressed = false
    private var tapLocation: CGEventTapLocation = .cghidEventTap
    private let stateHandler: FnStateHandler

    public init(stateHandler: @escaping FnStateHandler) {
        self.stateHandler = stateHandler
    }

    deinit {
        stop()
    }

    public static func canCreateEventTap() -> Bool {
        preferredTapLocation() != nil
    }

    private static func preferredTapLocation() -> CGEventTapLocation? {
        let candidates: [CGEventTapLocation] = [
            .cghidEventTap,
            .cgSessionEventTap,
            .cgAnnotatedSessionEventTap,
        ]
        return candidates.first(where: { canCreateEventTap(at: $0) })
    }

    private static func canCreateEventTap(at location: CGEventTapLocation) -> Bool {
        let mask = (1 << CGEventType.flagsChanged.rawValue)
        let tap = CGEvent.tapCreate(
            tap: location,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, _, event, _ in
                Unmanaged.passUnretained(event)
            },
            userInfo: nil
        )
        guard let tap else {
            return false
        }
        CFMachPortInvalidate(tap)
        return true
    }

    public func start() throws {
        guard !isRunning else { return }
        setupNSEventMonitors()

        guard let preferredTapLocation = Self.preferredTapLocation() else {
            if globalMonitor != nil || localMonitor != nil {
                isRunning = true
                return
            }
            throw MonitorError.eventTapUnavailable
        }

        self.tapLocation = preferredTapLocation

        let mask = (1 << CGEventType.flagsChanged.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else {
                return Unmanaged.passUnretained(event)
            }

            let monitor = Unmanaged<FnKeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = monitor.tap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }
            guard type == .flagsChanged else {
                return Unmanaged.passUnretained(event)
            }
            monitor.processFlags(event.flags)
            return Unmanaged.passUnretained(event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: preferredTapLocation,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: CGEventMask(mask),
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            throw MonitorError.eventTapUnavailable
        }

        self.tap = tap
        self.runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)

        guard let runLoopSource else {
            CFMachPortInvalidate(tap)
            self.tap = nil
            throw MonitorError.eventTapUnavailable
        }

        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        isRunning = true
    }

    public func stop() {
        guard isRunning else { return }

        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let tap {
            CFMachPortInvalidate(tap)
        }

        runLoopSource = nil
        tap = nil
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        isRunning = false
        isFnPressed = false
    }

    func processFlags(_ flags: CGEventFlags) {
        processFnPressed(flags.contains(.maskSecondaryFn))
    }

    func nextTransition(for flags: CGEventFlags) -> Bool? {
        let pressed = flags.contains(.maskSecondaryFn)
        return transitionIfNeeded(pressed)
    }

    private func setupNSEventMonitors() {
        if globalMonitor == nil {
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                self?.processFnPressed(event.modifierFlags.contains(.function))
            }
        }

        if localMonitor == nil {
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                self?.processFnPressed(event.modifierFlags.contains(.function))
                return event
            }
        }
    }

    private func processFnPressed(_ pressed: Bool) {
        guard let transition = transitionIfNeeded(pressed) else { return }
        stateHandler(transition)
    }

    private func transitionIfNeeded(_ pressed: Bool) -> Bool? {
        guard pressed != isFnPressed else {
            return nil
        }
        isFnPressed = pressed
        return pressed
    }
}
