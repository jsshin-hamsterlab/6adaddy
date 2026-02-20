import Foundation
import Testing
@testable import SixadaddyFnDictation

@Suite("AppConfig")
struct AppConfigTests {
    @Test("decodes legacy config with defaults for mixed-language fields")
    func decodeLegacyConfig() throws {
        let legacyJSON = """
        {
          "modelPath": "/tmp/model.bin",
          "language": "ko",
          "maxRecordingSeconds": 30,
          "logLevel": "info"
        }
        """

        let data = Data(legacyJSON.utf8)
        let config = try JSONDecoder().decode(AppConfig.self, from: data)

        #expect(config.modelPath == "/tmp/model.bin")
        #expect(config.language == "ko")
        #expect(config.fallbackLanguage == "auto")
        #expect(config.mixedLanguageEnabled == true)
        #expect(config.englishDictionary.isEmpty)
        #expect(config.englishRefineThreshold == 0.08)
    }

    @Test("normalizes dictionary entries and removes duplicates")
    func normalizeDictionary() {
        let config = AppConfig(
            modelPath: "/tmp/model.bin",
            englishDictionary: [" OpenAI ", "openai", "VSCode", "", "vscode"]
        )

        #expect(config.normalizedEnglishDictionary == ["OpenAI", "VSCode"])
    }
}
