import Foundation

public enum ModelProvisionOutcome: Equatable, Sendable {
    case existing
    case linkedLegacy(sourcePath: String)
    case downloaded
}

public struct ModelProvisionReport: Equatable, Sendable {
    public let modelPath: String
    public let outcome: ModelProvisionOutcome
}

@MainActor
public final class ModelProvisioner {
    public typealias DownloadHandler = (_ sourceURL: URL, _ destinationURL: URL) async throws -> Void

    private let fileManager: FileManager
    private let modelURL: URL
    private let downloadHandler: DownloadHandler

    public init(
        fileManager: FileManager = .default,
        modelURL: URL = URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin?download=true")!,
        downloadHandler: DownloadHandler? = nil
    ) {
        self.fileManager = fileManager
        self.modelURL = modelURL
        self.downloadHandler = downloadHandler ?? Self.defaultDownloadHandler(fileManager: fileManager)
    }

    public func ensureModel(
        at modelPath: String,
        legacyCandidates: [String]? = nil
    ) async throws -> ModelProvisionReport {
        let targetURL = URL(fileURLWithPath: (modelPath as NSString).expandingTildeInPath)
        if fileManager.fileExists(atPath: targetURL.path) {
            return ModelProvisionReport(modelPath: targetURL.path, outcome: .existing)
        }

        let parentDirectory = targetURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: parentDirectory, withIntermediateDirectories: true)

        let candidates = legacyCandidates ?? defaultLegacyCandidates(for: targetURL.lastPathComponent)
        if let linked = try linkOrCopyFirstExistingLegacyModel(
            to: targetURL,
            candidates: candidates
        ) {
            return ModelProvisionReport(modelPath: targetURL.path, outcome: .linkedLegacy(sourcePath: linked.path))
        }

        let partialURL = parentDirectory.appendingPathComponent("\(targetURL.lastPathComponent).download")
        try? fileManager.removeItem(at: partialURL)

        do {
            try await downloadHandler(modelURL, partialURL)
        } catch {
            try? fileManager.removeItem(at: partialURL)
            throw error
        }

        if fileManager.fileExists(atPath: targetURL.path) {
            try fileManager.removeItem(at: targetURL)
        }
        try fileManager.moveItem(at: partialURL, to: targetURL)

        return ModelProvisionReport(modelPath: targetURL.path, outcome: .downloaded)
    }

    private func linkOrCopyFirstExistingLegacyModel(
        to targetURL: URL,
        candidates: [String]
    ) throws -> URL? {
        for candidate in candidates {
            let candidateURL = URL(fileURLWithPath: (candidate as NSString).expandingTildeInPath)
            guard candidateURL.standardizedFileURL != targetURL.standardizedFileURL else { continue }
            guard fileManager.fileExists(atPath: candidateURL.path) else { continue }

            if fileManager.fileExists(atPath: targetURL.path) {
                try fileManager.removeItem(at: targetURL)
            }

            do {
                try fileManager.createSymbolicLink(at: targetURL, withDestinationURL: candidateURL)
            } catch {
                try fileManager.copyItem(at: candidateURL, to: targetURL)
            }
            return candidateURL
        }
        return nil
    }

    private func defaultLegacyCandidates(for fileName: String) -> [String] {
        var candidates: [String] = []

        let appSupportDirectory = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support", isDirectory: true)
        let currentDirectoryName = "6adaddyFnDictation"

        if let children = try? fileManager.contentsOfDirectory(
            at: appSupportDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for child in children {
                guard child.lastPathComponent != currentDirectoryName else { continue }
                guard (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
                guard child.lastPathComponent.hasSuffix("FnDictation") else { continue }

                let candidate = child
                    .appendingPathComponent("models", isDirectory: true)
                    .appendingPathComponent(fileName)
                candidates.append(candidate.path)
            }
        }

        candidates.append(
            appSupportDirectory
                .appendingPathComponent("SixadaddyFnDictation", isDirectory: true)
                .appendingPathComponent("models", isDirectory: true)
                .appendingPathComponent(fileName)
                .path
        )

        var seen = Set<String>()
        var deduped: [String] = []
        for candidate in candidates where !seen.contains(candidate) {
            seen.insert(candidate)
            deduped.append(candidate)
        }
        return deduped
    }

    private static func defaultDownloadHandler(fileManager: FileManager) -> DownloadHandler {
        { sourceURL, destinationURL in
            let (temporaryURL, response) = try await URLSession.shared.download(from: sourceURL)
            if let httpResponse = response as? HTTPURLResponse,
               !(200 ... 299).contains(httpResponse.statusCode)
            {
                throw AppError.sttFailed("모델 다운로드 실패(HTTP \(httpResponse.statusCode))")
            }

            if fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.removeItem(at: destinationURL)
            }
            try fileManager.moveItem(at: temporaryURL, to: destinationURL)
        }
    }
}
