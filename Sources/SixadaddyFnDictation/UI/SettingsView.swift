import Foundation
import SwiftUI

struct SettingsView: View {
    @ObservedObject var coordinator: AppCoordinator

    var body: some View {
        Form {
            Section("모델") {
                TextField("모델 경로", text: $coordinator.config.modelPath)
                    .textFieldStyle(.roundedBorder)
                Text("로컬 ggml-large-v3-turbo 모델 경로를 사용합니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("음성 인식") {
                Toggle("한글 기본 + 영어 단어 보정", isOn: $coordinator.config.mixedLanguageEnabled)

                TextField("기본 언어 코드", text: $coordinator.config.language)
                    .textFieldStyle(.roundedBorder)

                TextField("보조 언어 코드(자동 감지 권장: auto)", text: $coordinator.config.fallbackLanguage)
                    .textFieldStyle(.roundedBorder)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("영어 보정 민감도")
                        Spacer()
                        Text(String(format: "%.2f", coordinator.config.englishRefineThreshold))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $coordinator.config.englishRefineThreshold, in: 0 ... 1, step: 0.01)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("영어 사전 (줄바꿈으로 구분)")
                        .font(.subheadline)
                    TextEditor(text: englishDictionaryBinding)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 96)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                        )
                    Text("예: OpenAI, iTerm2, VSCode, Kubernetes")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Stepper(
                    value: $coordinator.config.maxRecordingSeconds,
                    in: 5 ... 120,
                    step: 1
                ) {
                    Text("최대 녹음 시간: \(coordinator.config.maxRecordingSeconds)초")
                }
            }

            Section("로그") {
                Picker("로그 레벨", selection: $coordinator.config.logLevel) {
                    ForEach(LogLevel.allCases, id: \.self) { level in
                        Text(level.displayTitle).tag(level)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("권한") {
                Text(permissionSummary(snapshot: coordinator.permissionSnapshot))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("개인정보 설정 열기") {
                        coordinator.openPrivacySettings()
                    }
                    Button("새로고침") {
                        coordinator.refreshPermissions()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(16)
        .frame(minWidth: 640, minHeight: 420)
        .onAppear {
            coordinator.refreshPermissions()
        }
    }

    private func permissionSummary(snapshot: PermissionSnapshot) -> String {
        if snapshot.allGranted {
            return "필수 권한이 모두 허용되어 있습니다."
        }
        let missing = snapshot.missingKinds.map(\.title).joined(separator: ", ")
        return "미허용 권한: \(missing)"
    }

    private var englishDictionaryBinding: Binding<String> {
        Binding(
            get: { coordinator.config.englishDictionary.joined(separator: "\n") },
            set: { value in
                coordinator.config.englishDictionary = parseDictionary(value)
            }
        )
    }

    private func parseDictionary(_ value: String) -> [String] {
        var seen = Set<String>()
        var words: [String] = []
        for line in value.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            words.append(trimmed)
        }
        return words
    }
}
