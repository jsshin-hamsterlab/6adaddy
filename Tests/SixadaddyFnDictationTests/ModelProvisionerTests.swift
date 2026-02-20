import Foundation
import Testing
@testable import SixadaddyFnDictation

@MainActor
@Suite("ModelProvisioner")
struct ModelProvisionerTests {
    @Test("returns existing when model file already exists")
    func existingModel() async throws {
        let fm = FileManager.default
        let workingDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: workingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workingDir) }

        let modelURL = workingDir.appendingPathComponent("ggml-large-v3-turbo.bin")
        try Data("existing".utf8).write(to: modelURL)

        var downloadCalled = false
        let provisioner = ModelProvisioner(
            fileManager: fm,
            modelURL: URL(string: "https://example.com/model.bin")!,
            downloadHandler: { _, _ in
                downloadCalled = true
            }
        )

        let report = try await provisioner.ensureModel(at: modelURL.path, legacyCandidates: [])
        #expect(report.outcome == .existing)
        #expect(downloadCalled == false)
    }

    @Test("links or copies legacy model when current path is missing")
    func legacyReuse() async throws {
        let fm = FileManager.default
        let workingDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: workingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workingDir) }

        let legacyURL = workingDir.appendingPathComponent("legacy.bin")
        let targetURL = workingDir.appendingPathComponent("current.bin")
        try Data("legacy-model".utf8).write(to: legacyURL)

        let provisioner = ModelProvisioner(
            fileManager: fm,
            modelURL: URL(string: "https://example.com/model.bin")!,
            downloadHandler: { _, _ in
                throw AppError.sttFailed("download should not be called")
            }
        )

        let report = try await provisioner.ensureModel(
            at: targetURL.path,
            legacyCandidates: [legacyURL.path]
        )
        #expect(report.outcome == .linkedLegacy(sourcePath: legacyURL.path))
        #expect(fm.fileExists(atPath: targetURL.path))
        #expect(try Data(contentsOf: targetURL) == Data("legacy-model".utf8))
    }

    @Test("downloads model when no local model exists")
    func downloadWhenMissing() async throws {
        let fm = FileManager.default
        let workingDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: workingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workingDir) }

        let targetURL = workingDir.appendingPathComponent("downloaded.bin")

        let provisioner = ModelProvisioner(
            fileManager: fm,
            modelURL: URL(string: "https://example.com/model.bin")!,
            downloadHandler: { _, destination in
                try Data("downloaded-model".utf8).write(to: destination)
            }
        )

        let report = try await provisioner.ensureModel(at: targetURL.path, legacyCandidates: [])
        #expect(report.outcome == .downloaded)
        #expect(fm.fileExists(atPath: targetURL.path))
        #expect(try Data(contentsOf: targetURL) == Data("downloaded-model".utf8))
    }
}
