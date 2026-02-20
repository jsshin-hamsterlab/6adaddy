import Foundation
import Testing
@testable import SixadaddyFnDictation

@Suite("TextPostProcessor")
struct TextPostProcessorTests {
    @Test("normalizeForInsertion composes decomposed hangul")
    func normalizeForInsertion() {
        let decomposed = "테스트 안녕"
        let normalized = TextPostProcessor.normalizeForInsertion(decomposed)
        #expect(normalized == "테스트 안녕")
    }

    @Test("mergePrimaryWithFallback replaces english tokens by index")
    func mergePrimaryWithFallback() {
        let merged = TextPostProcessor.mergePrimaryWithFallback(
            primary: "오픈에이아이 에이피아이 테스트",
            fallback: "OpenAI API 테스트",
            dictionary: ["OpenAI", "API"]
        )

        #expect(merged.text == "OpenAI API 테스트")
        #expect(merged.replacements == 2)
    }

    @Test("applySafeEnglishNormalization enforces dictionary casing")
    func normalizeDictionaryCasing() {
        let normalized = TextPostProcessor.applySafeEnglishNormalization(
            "openai vscode 테스트",
            dictionary: ["OpenAI", "VSCode"]
        )

        #expect(normalized == "OpenAI VSCode 테스트")
    }

    @Test("applySafeEnglishNormalization replaces built-in phrase mapping")
    func builtinPhraseMapping() {
        let normalized = TextPostProcessor.applySafeEnglishNormalization(
            "프로버전은 어떤가요?",
            dictionary: []
        )

        #expect(normalized == "Pro version은 어떤가요?")
    }

    @Test("applySafeEnglishNormalization replaces custom phrase mapping from dictionary")
    func customPhraseMapping() {
        let normalized = TextPostProcessor.applySafeEnglishNormalization(
            "플러스 버전도 궁금해요",
            dictionary: ["플러스 버전 = Plus version"]
        )

        #expect(normalized == "Plus version도 궁금해요")
    }
}
