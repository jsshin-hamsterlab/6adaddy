import Foundation

public final class WhisperRunner: SpeechTranscribing {
    private let executablePath: String
    private let timeoutSeconds: TimeInterval
    private let queue = DispatchQueue(label: "so.6adaddy.whisper.runner", qos: .userInitiated)

    public init(
        executablePath: String = WhisperRunner.defaultExecutablePath(),
        timeoutSeconds: TimeInterval = 120
    ) {
        self.executablePath = executablePath
        self.timeoutSeconds = timeoutSeconds
    }

    public static func defaultExecutablePath() -> String {
        let fm = FileManager.default

        if let executableURL = Bundle.main.executableURL {
            let bundled = executableURL.deletingLastPathComponent().appendingPathComponent("whisper-cli").path
            if fm.isExecutableFile(atPath: bundled) {
                return bundled
            }
        }

        if let override = ProcessInfo.processInfo.environment["SIXADADDY_WHISPER_CLI_PATH"],
           !override.isEmpty,
           fm.isExecutableFile(atPath: override)
        {
            return override
        }

        if let path = ProcessInfo.processInfo.environment["PATH"] {
            for directory in path.split(separator: ":") {
                let candidate = String(directory) + "/whisper-cli"
                if fm.isExecutableFile(atPath: candidate) {
                    return candidate
                }
            }
        }

        let candidates = [
            "/opt/homebrew/bin/whisper-cli",
            "/usr/local/bin/whisper-cli",
            "/usr/bin/whisper-cli",
        ]
        return candidates.first(where: { fm.isExecutableFile(atPath: $0) }) ?? "/opt/homebrew/bin/whisper-cli"
    }

    public func transcribe(audioURL: URL, language: String, modelPath: String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let result = try self.transcribeBlocking(
                        audioURL: audioURL,
                        language: language,
                        modelPath: modelPath,
                        prompt: nil
                    )
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    public func transcribe(audioURL: URL, modelPath: String, config: AppConfig) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let result = try self.transcribeHybridBlocking(
                        audioURL: audioURL,
                        modelPath: modelPath,
                        config: config
                    )
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func buildArguments(
        audioURL: URL,
        outputBaseURL: URL,
        modelPath: String,
        language: String,
        prompt: String? = nil
    ) -> [String] {
        var arguments: [String] = [
            "-m", modelPath,
            "-f", audioURL.path,
            "-l", language,
            "-otxt",
            "-of", outputBaseURL.path,
        ]
        if let prompt {
            let normalizedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            if !normalizedPrompt.isEmpty {
                arguments.append("--prompt")
                arguments.append(normalizedPrompt)
            }
        }
        return arguments
    }

    private func transcribeHybridBlocking(audioURL: URL, modelPath: String, config: AppConfig) throws -> String {
        let primaryLanguage = config.language.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "ko"
            : config.language
        let fallbackLanguage = config.fallbackLanguage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "auto"
            : config.fallbackLanguage
        let dictionary = config.normalizedEnglishDictionary
        let prompt = hybridPrompt(dictionary: dictionary)

        let primary = try transcribeBlocking(
            audioURL: audioURL,
            language: primaryLanguage,
            modelPath: modelPath,
            prompt: prompt
        )
        guard config.mixedLanguageEnabled else {
            return TextPostProcessor.applySafeEnglishNormalization(primary, dictionary: dictionary)
        }

        AppLogger.shared.log("혼합언어 보정: 2차 인식 시작(\(fallbackLanguage))")
        guard let fallback = try? transcribeBlocking(
            audioURL: audioURL,
            language: fallbackLanguage,
            modelPath: modelPath,
            prompt: prompt
        ) else {
            AppLogger.shared.log("혼합언어 보정: 2차 인식 실패, 1차 결과 사용", level: .warning)
            return TextPostProcessor.applySafeEnglishNormalization(primary, dictionary: dictionary)
        }

        let fallbackEnglishRatio = TextPostProcessor.englishTokenRatio(in: fallback)
        let hasDictionaryHit = TextPostProcessor.containsAnyDictionaryWord(text: fallback, dictionary: dictionary)
        let shouldMerge = fallbackEnglishRatio >= config.englishRefineThreshold || hasDictionaryHit

        guard shouldMerge else {
            AppLogger.shared.log(
                "혼합언어 보정 생략: 영어 비중 \(String(format: "%.2f", fallbackEnglishRatio)) < 임계치 \(String(format: "%.2f", config.englishRefineThreshold))"
            )
            return TextPostProcessor.applySafeEnglishNormalization(primary, dictionary: dictionary)
        }

        let merged = TextPostProcessor.mergePrimaryWithFallback(
            primary: primary,
            fallback: fallback,
            dictionary: dictionary
        )
        AppLogger.shared.log(
            "혼합언어 보정 적용: 교체 \(merged.replacements)건, 영어 비중 \(String(format: "%.2f", fallbackEnglishRatio))"
        )
        return TextPostProcessor.applySafeEnglishNormalization(merged.text, dictionary: dictionary)
    }

    private func transcribeBlocking(
        audioURL: URL,
        language: String,
        modelPath: String,
        prompt: String?
    ) throws -> String {
        let fm = FileManager.default

        guard fm.fileExists(atPath: executablePath) else {
            throw AppError.sttFailed("whisper-cli 실행 파일을 찾을 수 없습니다: \(executablePath)")
        }
        guard fm.fileExists(atPath: modelPath) else {
            throw AppError.sttFailed("모델 파일을 찾을 수 없습니다: \(modelPath)")
        }
        guard fm.fileExists(atPath: audioURL.path) else {
            throw AppError.sttFailed("녹음 파일을 찾을 수 없습니다.")
        }

        let outputBaseURL = fm.temporaryDirectory.appendingPathComponent("whisper-\(UUID().uuidString)")
        let outputTextURL = outputBaseURL.appendingPathExtension("txt")
        let errorPipe = Pipe()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = buildArguments(
            audioURL: audioURL,
            outputBaseURL: outputBaseURL,
            modelPath: modelPath,
            language: language,
            prompt: prompt
        )
        process.standardError = errorPipe

        do {
            try process.run()
        } catch {
            throw AppError.sttFailed("whisper-cli 실행에 실패했습니다: \(error.localizedDescription)")
        }

        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while process.isRunning {
            if Date() > deadline {
                process.terminate()
                throw AppError.sttFailed("whisper-cli 실행 시간이 초과되었습니다 (\(Int(timeoutSeconds))초).")
            }
            Thread.sleep(forTimeInterval: 0.05)
        }

        if process.terminationStatus != 0 {
            let stderrData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let stderrString = String(data: stderrData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "알 수 없는 오류"
            throw AppError.sttFailed("whisper-cli 종료 코드 \(process.terminationStatus): \(stderrString)")
        }

        guard let transcript = try? String(contentsOf: outputTextURL, encoding: .utf8) else {
            throw AppError.sttFailed("변환 결과 텍스트 파일을 읽지 못했습니다.")
        }

        try? fm.removeItem(at: outputTextURL)

        let normalized = TextPostProcessor.normalizeForInsertion(transcript)
        guard !normalized.isEmpty else {
            throw AppError.emptyTranscript
        }
        return normalized
    }

    private func hybridPrompt(dictionary: [String]) -> String {
        let guideline = "한국어가 기본이지만 기술용어/브랜드/코드/URL/이메일은 영어 원문 표기를 유지하세요."
        guard !dictionary.isEmpty else {
            return guideline
        }
        return "\(guideline) 우선 단어: \(dictionary.joined(separator: ", "))."
    }
}
