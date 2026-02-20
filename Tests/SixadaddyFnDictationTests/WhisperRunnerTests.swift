import Foundation
import Testing
@testable import SixadaddyFnDictation

@Suite("WhisperRunner")
struct WhisperRunnerTests {
    @Test("builds whisper arguments with model, audio, language, output")
    func buildArguments() {
        let runner = WhisperRunner(executablePath: "/usr/bin/true")
        let args = runner.buildArguments(
            audioURL: URL(fileURLWithPath: "/tmp/audio.wav"),
            outputBaseURL: URL(fileURLWithPath: "/tmp/out"),
            modelPath: "/tmp/model.bin",
            language: "ko"
        )

        #expect(args == ["-m", "/tmp/model.bin", "-f", "/tmp/audio.wav", "-l", "ko", "-otxt", "-of", "/tmp/out"])
    }

    @Test("builds whisper arguments with prompt when provided")
    func buildArgumentsWithPrompt() {
        let runner = WhisperRunner(executablePath: "/usr/bin/true")
        let args = runner.buildArguments(
            audioURL: URL(fileURLWithPath: "/tmp/audio.wav"),
            outputBaseURL: URL(fileURLWithPath: "/tmp/out"),
            modelPath: "/tmp/model.bin",
            language: "ko",
            prompt: "keep english words"
        )

        #expect(args == [
            "-m", "/tmp/model.bin",
            "-f", "/tmp/audio.wav",
            "-l", "ko",
            "-otxt",
            "-of", "/tmp/out",
            "--prompt", "keep english words",
        ])
    }

    @Test("returns transcript when whisper-cli succeeds")
    func transcribeSuccess() async throws {
        let fm = FileManager.default
        let workingDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: workingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workingDir) }

        let modelURL = workingDir.appendingPathComponent("model.bin")
        let audioURL = workingDir.appendingPathComponent("audio.wav")
        try Data("model".utf8).write(to: modelURL)
        try Data("audio".utf8).write(to: audioURL)

        let scriptURL = try makeExecutable(
            in: workingDir,
            name: "fake-whisper-success.sh",
            contents: """
            #!/bin/zsh
            out=""
            while [[ $# -gt 0 ]]; do
              if [[ "$1" == "-of" ]]; then
                out="$2"
                shift 2
                continue
              fi
              shift
            done
            echo "테스트 전사" > "${out}.txt"
            exit 0
            """
        )

        let runner = WhisperRunner(executablePath: scriptURL.path)
        let transcript = try await runner.transcribe(audioURL: audioURL, language: "ko", modelPath: modelURL.path)
        #expect(transcript == "테스트 전사")
    }

    @Test("throws sttFailed when whisper-cli exits non-zero")
    func transcribeFailure() async throws {
        let fm = FileManager.default
        let workingDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: workingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workingDir) }

        let modelURL = workingDir.appendingPathComponent("model.bin")
        let audioURL = workingDir.appendingPathComponent("audio.wav")
        try Data("model".utf8).write(to: modelURL)
        try Data("audio".utf8).write(to: audioURL)

        let scriptURL = try makeExecutable(
            in: workingDir,
            name: "fake-whisper-failure.sh",
            contents: """
            #!/bin/zsh
            echo "forced failure" >&2
            exit 7
            """
        )

        let runner = WhisperRunner(executablePath: scriptURL.path)

        await #expect(throws: AppError.self) {
            try await runner.transcribe(audioURL: audioURL, language: "ko", modelPath: modelURL.path)
        }
    }

    @Test("hybrid mode keeps english words from fallback transcript")
    func hybridModeEnglishMerge() async throws {
        let fm = FileManager.default
        let workingDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: workingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workingDir) }

        let modelURL = workingDir.appendingPathComponent("model.bin")
        let audioURL = workingDir.appendingPathComponent("audio.wav")
        try Data("model".utf8).write(to: modelURL)
        try Data("audio".utf8).write(to: audioURL)

        let scriptURL = try makeExecutable(
            in: workingDir,
            name: "fake-whisper-hybrid.sh",
            contents: """
            #!/bin/zsh
            out=""
            lang="ko"
            while [[ $# -gt 0 ]]; do
              if [[ "$1" == "-of" ]]; then
                out="$2"
                shift 2
                continue
              fi
              if [[ "$1" == "-l" ]]; then
                lang="$2"
                shift 2
                continue
              fi
              shift
            done

            if [[ "$lang" == "ko" ]]; then
              echo "오픈에이아이 에이피아이 테스트" > "${out}.txt"
            else
              echo "OpenAI API 테스트" > "${out}.txt"
            fi
            exit 0
            """
        )

        let runner = WhisperRunner(executablePath: scriptURL.path)
        let config = AppConfig(
            modelPath: modelURL.path,
            language: "ko",
            fallbackLanguage: "auto",
            mixedLanguageEnabled: true,
            englishDictionary: ["OpenAI", "API"],
            englishRefineThreshold: 0.01,
            maxRecordingSeconds: 30,
            logLevel: .info
        )
        let transcript = try await runner.transcribe(audioURL: audioURL, modelPath: modelURL.path, config: config)
        #expect(transcript == "OpenAI API 테스트")
    }

    private func makeExecutable(in directory: URL, name: String, contents: String) throws -> URL {
        let scriptURL = directory.appendingPathComponent(name)
        try contents.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        return scriptURL
    }
}
