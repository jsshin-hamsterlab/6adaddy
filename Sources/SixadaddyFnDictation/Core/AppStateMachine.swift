import Foundation

public enum AppEvent: Equatable, Sendable {
    case permissionsReady
    case permissionsMissing(PermissionKind)
    case recordingStarted(Date)
    case recordingFinished(URL)
    case transcriptionReady(String)
    case insertionSucceeded
    case failed(AppError)
    case reset
}

public enum AppStateMachine {
    public static func reduce(current: AppPhase, event: AppEvent) -> AppPhase {
        switch event {
        case .permissionsReady:
            return .idle
        case let .permissionsMissing(kind):
            return .error(.permissionDenied(kind))
        case let .recordingStarted(startedAt):
            return .recording(startedAt: startedAt)
        case let .recordingFinished(audioURL):
            return .transcribing(audioURL: audioURL)
        case let .transcriptionReady(text):
            return .inserting(text: text)
        case .insertionSucceeded, .reset:
            return .idle
        case let .failed(error):
            return .error(error)
        }
    }
}
