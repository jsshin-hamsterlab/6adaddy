import Combine
import Foundation

@MainActor
public final class SettingsStore: ObservableObject {
    @Published public var config: AppConfig {
        didSet {
            persist(config: config)
        }
    }

    private let configURL: URL
    private let encoder = JSONEncoder()

    public init(fileManager: FileManager = .default) {
        self.configURL = SettingsStore.makeConfigURL(fileManager: fileManager)
        self.config = Self.loadConfig(from: configURL, decoder: JSONDecoder()) ?? .default
    }

    private static func makeConfigURL(fileManager: FileManager) -> URL {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let appDirectory = appSupport.appendingPathComponent("6adaddyFnDictation", isDirectory: true)
        try? fileManager.createDirectory(at: appDirectory, withIntermediateDirectories: true)
        return appDirectory.appendingPathComponent("config.json")
    }

    private static func loadConfig(from url: URL, decoder: JSONDecoder) -> AppConfig? {
        guard let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? decoder.decode(AppConfig.self, from: data)
    }

    private func persist(config: AppConfig) {
        do {
            let data = try encoder.encode(config)
            try data.write(to: configURL, options: .atomic)
        } catch {
            AppLogger.shared.error("Failed to persist config: \(error.localizedDescription)")
        }
    }
}
