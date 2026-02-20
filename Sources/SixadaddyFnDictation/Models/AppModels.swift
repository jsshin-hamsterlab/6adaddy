import ApplicationServices
import Foundation

public enum PermissionKind: String, Codable, CaseIterable, Sendable {
    case microphone
    case accessibility
    case inputMonitoring

    public var title: String {
        switch self {
        case .microphone:
            return "마이크"
        case .accessibility:
            return "손쉬운 사용"
        case .inputMonitoring:
            return "입력 모니터링"
        }
    }
}

public struct PermissionSnapshot: Equatable, Sendable {
    public var microphone: Bool
    public var accessibility: Bool
    public var inputMonitoring: Bool

    public init(microphone: Bool, accessibility: Bool, inputMonitoring: Bool) {
        self.microphone = microphone
        self.accessibility = accessibility
        self.inputMonitoring = inputMonitoring
    }

    public static let empty = PermissionSnapshot(
        microphone: false,
        accessibility: false,
        inputMonitoring: false
    )

    public var allGranted: Bool {
        microphone && accessibility && inputMonitoring
    }

    public var missingKinds: [PermissionKind] {
        var missing: [PermissionKind] = []
        if !microphone { missing.append(.microphone) }
        if !accessibility { missing.append(.accessibility) }
        if !inputMonitoring { missing.append(.inputMonitoring) }
        return missing
    }
}

public enum AppError: Error, Equatable, Sendable {
    case permissionDenied(PermissionKind)
    case fnCaptureUnavailable
    case recordingFailed(String)
    case sttFailed(String)
    case insertionFailed(String)
    case emptyTranscript
}

public enum AppPhase: Equatable, Sendable {
    case idle
    case recording(startedAt: Date)
    case transcribing(audioURL: URL)
    case inserting(text: String)
    case error(AppError)
}

public enum LogLevel: String, Codable, CaseIterable, Sendable {
    case debug
    case info
    case warning
    case error

    public var displayTitle: String {
        switch self {
        case .debug:
            return "디버그"
        case .info:
            return "정보"
        case .warning:
            return "경고"
        case .error:
            return "오류"
        }
    }
}

public struct AppConfig: Codable, Equatable, Sendable {
    public var modelPath: String
    public var language: String
    public var fallbackLanguage: String
    public var mixedLanguageEnabled: Bool
    public var englishDictionary: [String]
    public var englishRefineThreshold: Double
    public var maxRecordingSeconds: Int
    public var logLevel: LogLevel

    public init(
        modelPath: String,
        language: String = "ko",
        fallbackLanguage: String = "auto",
        mixedLanguageEnabled: Bool = true,
        englishDictionary: [String] = [],
        englishRefineThreshold: Double = 0.08,
        maxRecordingSeconds: Int = 30,
        logLevel: LogLevel = .info
    ) {
        self.modelPath = modelPath
        self.language = language
        self.fallbackLanguage = fallbackLanguage
        self.mixedLanguageEnabled = mixedLanguageEnabled
        self.englishDictionary = Self.normalizedDictionary(from: englishDictionary)
        self.englishRefineThreshold = min(max(englishRefineThreshold, 0), 1)
        self.maxRecordingSeconds = maxRecordingSeconds
        self.logLevel = logLevel
    }

    public static let `default` = AppConfig(
        modelPath: "\(NSHomeDirectory())/Library/Application Support/6adaddyFnDictation/models/ggml-large-v3-turbo.bin",
        language: "ko",
        fallbackLanguage: "auto",
        mixedLanguageEnabled: true,
        englishDictionary: [],
        englishRefineThreshold: 0.08,
        maxRecordingSeconds: 30,
        logLevel: .info
    )

    public var normalizedEnglishDictionary: [String] {
        Self.normalizedDictionary(from: englishDictionary)
    }

    enum CodingKeys: String, CodingKey {
        case modelPath
        case language
        case fallbackLanguage
        case mixedLanguageEnabled
        case englishDictionary
        case englishRefineThreshold
        case maxRecordingSeconds
        case logLevel
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let modelPath = try container.decode(String.self, forKey: .modelPath)
        let language = try container.decodeIfPresent(String.self, forKey: .language) ?? "ko"
        let fallbackLanguage = try container.decodeIfPresent(String.self, forKey: .fallbackLanguage) ?? "auto"
        let mixedLanguageEnabled = try container.decodeIfPresent(Bool.self, forKey: .mixedLanguageEnabled) ?? true
        let englishDictionary = try container.decodeIfPresent([String].self, forKey: .englishDictionary) ?? []
        let englishRefineThreshold = try container.decodeIfPresent(Double.self, forKey: .englishRefineThreshold) ?? 0.08
        let maxRecordingSeconds = try container.decodeIfPresent(Int.self, forKey: .maxRecordingSeconds) ?? 30
        let logLevel = try container.decodeIfPresent(LogLevel.self, forKey: .logLevel) ?? .info

        self.init(
            modelPath: modelPath,
            language: language,
            fallbackLanguage: fallbackLanguage,
            mixedLanguageEnabled: mixedLanguageEnabled,
            englishDictionary: englishDictionary,
            englishRefineThreshold: englishRefineThreshold,
            maxRecordingSeconds: maxRecordingSeconds,
            logLevel: logLevel
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(modelPath, forKey: .modelPath)
        try container.encode(language, forKey: .language)
        try container.encode(fallbackLanguage, forKey: .fallbackLanguage)
        try container.encode(mixedLanguageEnabled, forKey: .mixedLanguageEnabled)
        try container.encode(normalizedEnglishDictionary, forKey: .englishDictionary)
        try container.encode(englishRefineThreshold, forKey: .englishRefineThreshold)
        try container.encode(maxRecordingSeconds, forKey: .maxRecordingSeconds)
        try container.encode(logLevel, forKey: .logLevel)
    }

    private static func normalizedDictionary(from dictionary: [String]) -> [String] {
        var seen = Set<String>()
        var normalized: [String] = []
        for raw in dictionary {
            let word = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !word.isEmpty else { continue }
            let key = word.lowercased()
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            normalized.append(word)
        }
        return normalized
    }
}

public protocol SpeechTranscribing: Sendable {
    func transcribe(audioURL: URL, language: String, modelPath: String) async throws -> String
}

public protocol TextInserting: Sendable {
    func insertAtFocusedElement(_ text: String) throws
    func insert(_ text: String, into element: AXUIElement) throws
    func captureFocusedElement() throws -> AXUIElement
}
