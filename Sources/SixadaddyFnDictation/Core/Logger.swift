import Foundation
import os

public final class AppLogger: @unchecked Sendable {
    public static let shared = AppLogger()

    private let logger = Logger(subsystem: "so.6adaddy.local", category: "6adaddyFnDictation")

    private init() {}

    public func log(_ message: String, level: LogLevel = .info) {
        switch level {
        case .debug:
            logger.debug("\(message, privacy: .public)")
        case .info:
            logger.info("\(message, privacy: .public)")
        case .warning:
            logger.warning("\(message, privacy: .public)")
        case .error:
            logger.error("\(message, privacy: .public)")
        }
    }

    public func error(_ message: String) {
        log(message, level: .error)
    }
}
