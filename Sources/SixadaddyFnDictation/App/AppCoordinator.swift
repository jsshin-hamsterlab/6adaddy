import ApplicationServices
import AppKit
import Combine
import Foundation

@MainActor
public final class AppCoordinator: ObservableObject {
    @Published public private(set) var phase: AppPhase = .idle
    @Published public private(set) var permissionSnapshot: PermissionSnapshot = .empty
    @Published public private(set) var statusMessage: String = "준비 완료"
    @Published public private(set) var lastTranscript: String = ""
    @Published public var config: AppConfig {
        didSet {
            settingsStore.config = config
        }
    }

    private let settingsStore: SettingsStore
    private let permissionManager: PermissionManager
    private let audioRecorder: AudioRecorder
    private let whisperRunner: WhisperRunner
    private let modelProvisioner: ModelProvisioner
    private let textInjector: TextInserting
    private var fnKeyMonitor: FnKeyMonitor?
    private var cancellables = Set<AnyCancellable>()
    private var hasStarted = false
    private var pendingInsertionTarget: AXUIElement?
    private var pendingInsertionPid: pid_t?

    public init(
        settingsStore: SettingsStore = SettingsStore(),
        permissionManager: PermissionManager = PermissionManager(),
        audioRecorder: AudioRecorder = AudioRecorder(),
        modelProvisioner: ModelProvisioner = ModelProvisioner(),
        textInjector: TextInserting = TextInjector(),
        whisperExecutablePath: String = WhisperRunner.defaultExecutablePath()
    ) {
        self.settingsStore = settingsStore
        self.permissionManager = permissionManager
        self.audioRecorder = audioRecorder
        self.modelProvisioner = modelProvisioner
        self.textInjector = textInjector
        self.config = settingsStore.config
        self.whisperRunner = WhisperRunner(executablePath: whisperExecutablePath)

        bindStores()
    }

    public var menuBarSymbolName: String {
        switch phase {
        case .idle:
            return "mic"
        case .recording:
            return "record.circle.fill"
        case .transcribing:
            return "waveform"
        case .inserting:
            return "text.cursor"
        case .error:
            return "exclamationmark.triangle.fill"
        }
    }

    public func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        Task {
            await bootstrap()
        }
    }

    public func refreshPermissions() {
        permissionManager.refresh()
        permissionSnapshot = permissionManager.snapshot
        if permissionSnapshot.allGranted {
            do {
                try startFnMonitoring()
                transition(to: .permissionsReady)
                statusMessage = "준비 완료"
            } catch {
                transition(to: .failed(.fnCaptureUnavailable))
                statusMessage = "fn 키 감지를 시작할 수 없습니다."
            }
        } else {
            let missing = permissionSnapshot.missingKinds.first ?? .microphone
            transition(to: .permissionsMissing(missing))
            statusMessage = "권한 필요: \(permissionSnapshot.missingKinds.map(\.title).joined(separator: ", "))"
        }
    }

    public func requestPermissions() {
        Task {
            await permissionManager.requestAndPromptAll()
            refreshPermissions()
        }
    }

    public func openPrivacySettings() {
        let kind = permissionSnapshot.missingKinds.first
        permissionManager.openPrivacySettings(for: kind)
    }

    public func openSettingsWindow() {
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }

    public func quit() {
        NSApplication.shared.terminate(nil)
    }

    private func bindStores() {
        permissionManager.$snapshot
            .receive(on: RunLoop.main)
            .sink { [weak self] snapshot in
                self?.permissionSnapshot = snapshot
            }
            .store(in: &cancellables)
    }

    private func bootstrap() async {
        statusMessage = "모델 확인 중…"
        do {
            try await ensureModelReady()
        } catch {
            let message = "모델 준비 실패: \(error.localizedDescription)"
            transition(to: .failed(.sttFailed(message)))
            statusMessage = message
            AppLogger.shared.error(message)
            return
        }

        _ = await permissionManager.requestMicrophoneIfNeeded()
        refreshPermissions()
    }

    private func startFnMonitoring() throws {
        if let fnKeyMonitor, fnKeyMonitor.isRunning {
            return
        }
        let monitor = FnKeyMonitor { [weak self] isPressed in
            guard let self else { return }
            Task { @MainActor [weak self] in
                self?.handleFnStateChange(isPressed: isPressed)
            }
        }
        try monitor.start()
        fnKeyMonitor = monitor
    }

    private func handleFnStateChange(isPressed: Bool) {
        if isPressed {
            beginRecording()
        } else {
            finishRecording()
        }
    }

    private func beginRecording() {
        guard phase.canBeginRecording else { return }

        do {
            _ = try audioRecorder.startRecording(maxDuration: TimeInterval(config.maxRecordingSeconds))
            transition(to: .recordingStarted(Date()))
            statusMessage = "녹음 중… (fn 키를 누른 상태 유지)"
            AppLogger.shared.log("녹음 시작")
        } catch {
            transition(to: .failed(.recordingFailed(error.localizedDescription)))
            statusMessage = "녹음 시작 실패"
            AppLogger.shared.error("녹음 시작 실패: \(error.localizedDescription)")
        }
    }

    private func captureInsertionTarget() {
        pendingInsertionPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        do {
            pendingInsertionTarget = try textInjector.captureFocusedElement()
        } catch {
            pendingInsertionTarget = nil
        }
    }

    private func finishRecording() {
        guard phase.canFinishRecording else { return }
        captureInsertionTarget()
        var transcribedTextForFallback: String?
        let audioURL: URL
        do {
            audioURL = try audioRecorder.stopRecording()
            transition(to: .recordingFinished(audioURL))
            if config.mixedLanguageEnabled {
                statusMessage = "음성 변환 중… (한/영 보정)"
            } else {
                statusMessage = "음성 변환 중…"
            }
            AppLogger.shared.log("녹음 종료: \(audioURL.path)")
        } catch {
            transition(to: .failed(.recordingFailed(error.localizedDescription)))
            statusMessage = "녹음 종료 실패"
            AppLogger.shared.error("녹음 종료 실패: \(error.localizedDescription)")
            return
        }

        Task {
            defer {
                try? FileManager.default.removeItem(at: audioURL)
            }
            do {
                try await ensureModelReady()
                let transcript = try await whisperRunner.transcribe(
                    audioURL: audioURL,
                    modelPath: config.modelPath,
                    config: config
                )
                transcribedTextForFallback = transcript
                lastTranscript = transcript
                transition(to: .transcriptionReady(transcript))
                statusMessage = "텍스트 입력 중…"
                try await MainActor.run {
                    defer {
                        pendingInsertionTarget = nil
                        pendingInsertionPid = nil
                    }
                    activateInsertionAppIfNeeded()
                    if let element = pendingInsertionTarget {
                        try textInjector.insert(transcript, into: element)
                    } else {
                        if let pid = pendingInsertionPid,
                           NSWorkspace.shared.frontmostApplication?.processIdentifier != pid
                        {
                            throw AppError.insertionFailed("대상 앱이 활성화되지 않아 텍스트를 입력할 수 없습니다. 원래 입력하던 앱으로 돌아간 뒤 다시 시도해주세요.")
                        }
                        try textInjector.insertAtFocusedElement(transcript)
                    }
                }
                transition(to: .insertionSucceeded)
                statusMessage = "입력 완료"
                AppLogger.shared.log("텍스트 입력 완료")
            } catch let appError as AppError {
                transition(to: .failed(appError))
                if case .insertionFailed = appError,
                   let transcribedTextForFallback
                {
                    copyToClipboardForRecovery(transcribedTextForFallback)
                    statusMessage = "오류: \(describe(error: appError)) (텍스트를 클립보드에 복사함)"
                } else {
                    statusMessage = "오류: \(describe(error: appError))"
                }
                AppLogger.shared.error("파이프라인 오류(AppError): \(describe(error: appError))")
            } catch {
                let wrapped = AppError.sttFailed(error.localizedDescription)
                transition(to: .failed(wrapped))
                statusMessage = "오류: \(error.localizedDescription)"
                AppLogger.shared.error("파이프라인 오류: \(error.localizedDescription)")
            }
        }
    }

    private func ensureModelReady() async throws {
        let report = try await modelProvisioner.ensureModel(at: config.modelPath)
        if report.modelPath != config.modelPath {
            config.modelPath = report.modelPath
        }

        switch report.outcome {
        case .existing:
            AppLogger.shared.log("모델 확인 완료: \(report.modelPath)")
        case let .linkedLegacy(sourcePath):
            AppLogger.shared.log("기존 모델 재사용: \(sourcePath) -> \(report.modelPath)")
        case .downloaded:
            AppLogger.shared.log("모델 자동 다운로드 완료: \(report.modelPath)")
        }
    }

    private func transition(to event: AppEvent) {
        phase = AppStateMachine.reduce(current: phase, event: event)
    }

    private func describe(error: AppError) -> String {
        switch error {
        case let .permissionDenied(kind):
            return "권한 거부: \(kind.title)"
        case .fnCaptureUnavailable:
            return "fn 키 감지를 사용할 수 없습니다."
        case let .recordingFailed(message):
            return "녹음 실패 - \(message)"
        case let .sttFailed(message):
            return "음성 변환 실패 - \(message)"
        case let .insertionFailed(message):
            return "텍스트 입력 실패 - \(message)"
        case .emptyTranscript:
            return "인식된 텍스트가 없습니다."
        }
    }

    private func activateInsertionAppIfNeeded() {
        guard let pid = pendingInsertionPid,
              let app = NSRunningApplication(processIdentifier: pid)
        else {
            return
        }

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

    private func copyToClipboardForRecovery(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        AppLogger.shared.log("삽입 실패로 변환 텍스트를 클립보드에 보관")
    }
}

private extension AppPhase {
    var canBeginRecording: Bool {
        switch self {
        case .idle, .error:
            return true
        case .recording, .transcribing, .inserting:
            return false
        }
    }

    var canFinishRecording: Bool {
        if case .recording = self {
            return true
        }
        return false
    }
}
