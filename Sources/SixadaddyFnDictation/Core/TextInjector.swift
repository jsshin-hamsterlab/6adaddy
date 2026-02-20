import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Foundation

public final class TextInjector: TextInserting {
    private struct TextSnapshot {
        let value: String?
        let selectedRange: CFRange?

        var isVerifiable: Bool {
            value != nil || selectedRange != nil
        }
    }

    public init() {}

    public func insertAtFocusedElement(_ text: String) throws {
        let normalized = text
            .precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return }

        if let focused = try? captureFocusedElement() {
            try insert(normalized, into: focused)
            return
        }

        AppLogger.shared.log("포커스 요소를 찾지 못해 이벤트 기반 입력으로 전환", level: .warning)
        let targetPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        activateTargetApplication(targetPid)
        if try insertViaITerm2AppleScript(normalized, targetPid: targetPid) {
            AppLogger.shared.log("iTerm2 AppleScript 삽입 성공")
            return
        }
        _ = try pasteByClipboard(normalized, targetPid: targetPid)
        _ = try typeByKeyboardEvents(normalized, targetPid: targetPid)

        throw AppError.insertionFailed("포커스된 입력 요소를 확인하지 못해 자동 입력 성공 여부를 검증할 수 없습니다.")
    }

    public func insert(_ text: String, into element: AXUIElement) throws {
        let normalized = text
            .precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return }

        let pid = pid(for: element)
        activateTargetApplication(pid)
        if try insertViaITerm2AppleScript(normalized, targetPid: pid) {
            AppLogger.shared.log("iTerm2 AppleScript 삽입 성공")
            return
        }
        raiseWindowIfPossible(for: element)
        focusIfPossible(element)
        let beforeSnapshot = snapshot(of: element)

        if (try? insertUsingSelectedRange(text: normalized, element: element)) == true {
            AppLogger.shared.log("AX selectedRange 직접 삽입 성공")
            return
        }

        let fallbackPid = pid ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        if !beforeSnapshot.isVerifiable {
            AppLogger.shared.log("대상 요소 상태(값/커서)를 읽을 수 없어 fallback 성공 검증 불가", level: .warning)
        }

        if try pasteByClipboard(normalized, targetPid: fallbackPid),
           verifyInsertionChanged(from: beforeSnapshot, on: element)
        {
            AppLogger.shared.log("붙여넣기 fallback 삽입 성공")
            return
        }

        if try typeByKeyboardEvents(normalized, targetPid: fallbackPid),
           verifyInsertionChanged(from: beforeSnapshot, on: element)
        {
            AppLogger.shared.log("유니코드 타이핑 fallback 삽입 성공")
            return
        }

        throw AppError.insertionFailed("자동 입력을 시도했지만 입력 결과를 확인하지 못했습니다. 권한/포커스 상태를 확인해주세요.")
    }

    public func captureFocusedElement() throws -> AXUIElement {
        try focusedElement()
    }

    func insertUsingSelectedRange(text: String, element: AXUIElement) throws -> Bool {
        var valueRef: CFTypeRef?
        let valueResult = AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &valueRef)
        guard valueResult == .success, let currentValue = valueRef as? String else {
            return false
        }

        var isSettable = DarwinBoolean(false)
        let settableResult = AXUIElementIsAttributeSettable(
            element,
            kAXValueAttribute as CFString,
            &isSettable
        )
        guard settableResult == .success, isSettable.boolValue else {
            return false
        }

        var selectedRangeRef: CFTypeRef?
        let selectedRangeResult = AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            &selectedRangeRef
        )
        guard selectedRangeResult == .success,
              let selectedRangeRef,
              CFGetTypeID(selectedRangeRef) == AXValueGetTypeID()
        else {
            return false
        }

        let selectedRangeAX = unsafeDowncast(selectedRangeRef, to: AXValue.self)
        guard AXValueGetType(selectedRangeAX) == .cfRange else {
            return false
        }

        var range = CFRange()
        guard AXValueGetValue(selectedRangeAX, .cfRange, &range) else {
            return false
        }

        guard let merged = Self.applyInsertion(original: currentValue, insertion: text, selectedRange: range) else {
            return false
        }

        let setValueResult = AXUIElementSetAttributeValue(
            element,
            kAXValueAttribute as CFString,
            merged.newValue as NSString
        )
        guard setValueResult == .success else { return false }

        var newRange = CFRange(location: merged.newCursorLocation, length: 0)
        if let newRangeAX = AXValueCreate(.cfRange, &newRange) {
            _ = AXUIElementSetAttributeValue(
                element,
                kAXSelectedTextRangeAttribute as CFString,
                newRangeAX
            )
        }

        return true
    }

    func focusedElement() throws -> AXUIElement {
        let systemWideElement = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(
            systemWideElement,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        )
        guard result == .success, let focusedElement = focusedRef else {
            throw AppError.insertionFailed("현재 포커스된 입력 요소를 찾을 수 없습니다.")
        }
        return unsafeDowncast(focusedElement, to: AXUIElement.self)
    }

    static func applyInsertion(
        original: String,
        insertion: String,
        selectedRange: CFRange
    ) -> (newValue: String, newCursorLocation: Int)? {
        guard selectedRange.location >= 0, selectedRange.length >= 0 else {
            return nil
        }

        let ns = original as NSString
        let location = Int(selectedRange.location)
        let length = Int(selectedRange.length)
        let range = NSRange(location: location, length: length)
        guard location <= ns.length, location + length <= ns.length else {
            return nil
        }
        let newValue = ns.replacingCharacters(in: range, with: insertion)
        let newCursor = range.location + (insertion as NSString).length
        return (newValue, newCursor)
    }

    // MARK: - Fallbacks

    private func typeByKeyboardEvents(_ text: String, targetPid: pid_t?) throws -> Bool {
        if let targetPid {
            activateTargetApplication(targetPid)
        }

        let utf16 = Array(text.utf16)
        guard !utf16.isEmpty else { return true }

        guard let source = CGEventSource(stateID: .hidSystemState) else {
            return false
        }

        let chunks = chunkUTF16(utf16, maxChunkSize: 20)
        for chunk in chunks {
            guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
            else {
                return false
            }

            chunk.withUnsafeBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                keyDown.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: base)
                keyUp.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: base)
            }

            post(event: keyDown, targetPid: targetPid)
            post(event: keyUp, targetPid: targetPid)
            usleep(2_000)
        }
        return true
    }

    private func pasteByClipboard(_ text: String, targetPid: pid_t?) throws -> Bool {
        if let targetPid {
            activateTargetApplication(targetPid)
        }

        let pasteboard = NSPasteboard.general
        let snapshot = snapshotPasteboard(pasteboard)
        var shouldRestore = true

        defer {
            if shouldRestore {
                restorePasteboard(pasteboard, snapshot: snapshot)
            }
        }

        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            return false
        }
        let injectionChangeCount = pasteboard.changeCount

        // Ensure pasteboard is ready before Cmd+V.
        usleep(30_000)

        guard let source = CGEventSource(stateID: .hidSystemState) else {
            return false
        }

        let commandKey = CGKeyCode(kVK_Command)
        let vKey = CGKeyCode(kVK_ANSI_V)
        guard let commandDown = CGEvent(keyboardEventSource: source, virtualKey: commandKey, keyDown: true),
              let commandUp = CGEvent(keyboardEventSource: source, virtualKey: commandKey, keyDown: false),
              let vDown = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true),
              let vUp = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false)
        else {
            return false
        }

        commandDown.flags = .maskCommand
        vDown.flags = .maskCommand
        vUp.flags = .maskCommand

        post(event: commandDown, targetPid: targetPid)
        post(event: vDown, targetPid: targetPid)
        post(event: vUp, targetPid: targetPid)
        post(event: commandUp, targetPid: targetPid)

        // Let the target app consume Cmd+V before we restore the clipboard.
        usleep(150_000)
        shouldRestore = pasteboard.changeCount == injectionChangeCount
        return true
    }

    private struct PasteboardSnapshot {
        var items: [[String: Data]]
    }

    private func snapshotPasteboard(_ pasteboard: NSPasteboard) -> PasteboardSnapshot {
        let items = pasteboard.pasteboardItems?.map { item in
            var collected: [String: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    collected[type.rawValue] = data
                }
            }
            return collected
        } ?? [[String: Data]]()
        return PasteboardSnapshot(items: items)
    }

    private func restorePasteboard(_ pasteboard: NSPasteboard, snapshot: PasteboardSnapshot) {
        pasteboard.clearContents()
        guard !snapshot.items.isEmpty else { return }

        let restoredItems: [NSPasteboardItem] = snapshot.items.map { dictionary in
            let item = NSPasteboardItem()
            for (rawType, data) in dictionary {
                item.setData(data, forType: NSPasteboard.PasteboardType(rawType))
            }
            return item
        }

        _ = pasteboard.writeObjects(restoredItems)
    }

    private func post(event: CGEvent, targetPid: pid_t?) {
        if let targetPid {
            let frontmostPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
            if frontmostPid == targetPid {
                event.post(tap: .cghidEventTap)
            } else {
                event.postToPid(targetPid)
            }
            return
        }

        event.post(tap: .cghidEventTap)
    }

    private func insertViaITerm2AppleScript(_ text: String, targetPid: pid_t?) throws -> Bool {
        guard let targetPid,
              let app = NSRunningApplication(processIdentifier: targetPid),
              app.bundleIdentifier == "com.googlecode.iterm2"
        else {
            return false
        }

        let tempFileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("6adaddy-iterm-\(UUID().uuidString)")
            .appendingPathExtension("txt")

        do {
            try text.write(to: tempFileURL, atomically: true, encoding: .utf8)
        } catch {
            AppLogger.shared.log("iTerm2 삽입용 임시 파일 생성 실패: \(error.localizedDescription)", level: .warning)
            return false
        }
        defer {
            try? FileManager.default.removeItem(at: tempFileURL)
        }

        let writeScript = [
            "on run argv",
            "set textPath to item 1 of argv",
            "set textFile to POSIX file textPath",
            "tell application \"iTerm2\"",
            "activate",
            "if not (exists current window) then return \"NO_WINDOW\"",
            "tell current session of current window",
            "write contents of file textFile newline NO",
            "end tell",
            "end tell",
            "return \"OK\"",
            "end run",
        ]
        switch runAppleScript(lines: writeScript, argv: [tempFileURL.path]) {
        case .ok:
            return true
        case .noWindow:
            AppLogger.shared.log("iTerm2 창이 없어 삽입을 건너뜀", level: .warning)
            return false
        case let .failed(message):
            AppLogger.shared.log("iTerm2 파일기반 AppleScript 삽입 실패: \(message)", level: .warning)
            return false
        }
    }

    private enum AppleScriptResult {
        case ok
        case noWindow
        case failed(String)
    }

    private func runAppleScript(lines: [String], argv: [String] = []) -> AppleScriptResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")

        var arguments: [String] = []
        for line in lines {
            arguments.append("-e")
            arguments.append(line)
        }
        arguments.append(contentsOf: argv)
        process.arguments = arguments

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        do {
            try process.run()
        } catch {
            return .failed("실행 실패: \(error.localizedDescription)")
        }

        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let stderrData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let stderrString = String(data: stderrData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "알 수 없는 오류"
            return .failed(stderrString)
        }

        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: outputData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if output == "NO_WINDOW" {
            return .noWindow
        }
        return .ok
    }

    private func pid(for element: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        let result = AXUIElementGetPid(element, &pid)
        return (result == .success && pid != 0) ? pid : nil
    }

    private func activateTargetApplication(_ pid: pid_t?) {
        guard let pid, let app = NSRunningApplication(processIdentifier: pid) else { return }
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid {
            return
        }

        let deadline = Date().addingTimeInterval(0.8)
        while Date() < deadline {
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid {
                return
            }
            _ = app.activate(options: [.activateAllWindows])
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
    }

    private func focusIfPossible(_ element: AXUIElement) {
        _ = AXUIElementSetAttributeValue(
            element,
            kAXFocusedAttribute as CFString,
            kCFBooleanTrue
        )
    }

    private func snapshot(of element: AXUIElement) -> TextSnapshot {
        TextSnapshot(
            value: currentValue(of: element),
            selectedRange: currentSelectedRange(of: element)
        )
    }

    private func currentValue(of element: AXUIElement) -> String? {
        var valueRef: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(
            element,
            kAXValueAttribute as CFString,
            &valueRef
        )
        guard result == .success else { return nil }
        return valueRef as? String
    }

    private func currentSelectedRange(of element: AXUIElement) -> CFRange? {
        var selectedRangeRef: CFTypeRef?
        let selectedRangeResult = AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            &selectedRangeRef
        )
        guard selectedRangeResult == .success,
              let selectedRangeRef,
              CFGetTypeID(selectedRangeRef) == AXValueGetTypeID()
        else {
            return nil
        }

        let selectedRangeAX = unsafeDowncast(selectedRangeRef, to: AXValue.self)
        guard AXValueGetType(selectedRangeAX) == .cfRange else {
            return nil
        }
        var range = CFRange()
        guard AXValueGetValue(selectedRangeAX, .cfRange, &range) else {
            return nil
        }
        return range
    }

    private func verifyInsertionChanged(from before: TextSnapshot, on element: AXUIElement) -> Bool {
        guard before.isVerifiable else {
            return false
        }

        let deadline = Date().addingTimeInterval(0.5)
        while Date() < deadline {
            let current = snapshot(of: element)
            if hasChanged(before: before, after: current) {
                return true
            }
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }

        AppLogger.shared.log("fallback 입력 이벤트 후 대상 요소 값 변화 감지 실패", level: .warning)
        return false
    }

    private func hasChanged(before: TextSnapshot, after: TextSnapshot) -> Bool {
        if let beforeValue = before.value, let afterValue = after.value, beforeValue != afterValue {
            return true
        }
        if let beforeRange = before.selectedRange, let afterRange = after.selectedRange {
            return beforeRange.location != afterRange.location || beforeRange.length != afterRange.length
        }
        return false
    }

    private func chunkUTF16(_ utf16: [UInt16], maxChunkSize: Int) -> [[UInt16]] {
        guard maxChunkSize > 0 else { return [utf16] }
        var chunks: [[UInt16]] = []
        var index = 0

        while index < utf16.count {
            var end = min(index + maxChunkSize, utf16.count)
            if end < utf16.count,
               isHighSurrogate(utf16[end - 1]),
               isLowSurrogate(utf16[end])
            {
                end += 1
            }
            chunks.append(Array(utf16[index..<end]))
            index = end
        }

        return chunks
    }

    private func isHighSurrogate(_ codeUnit: UInt16) -> Bool {
        codeUnit >= 0xD800 && codeUnit <= 0xDBFF
    }

    private func isLowSurrogate(_ codeUnit: UInt16) -> Bool {
        codeUnit >= 0xDC00 && codeUnit <= 0xDFFF
    }

    private func raiseWindowIfPossible(for element: AXUIElement) {
        var windowRef: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(
            element,
            kAXWindowAttribute as CFString,
            &windowRef
        )
        guard result == .success, let windowRef else { return }
        let window = unsafeDowncast(windowRef, to: AXUIElement.self)
        _ = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        _ = AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
    }
}
