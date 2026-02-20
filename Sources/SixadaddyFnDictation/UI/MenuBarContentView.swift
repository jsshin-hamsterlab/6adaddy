import SwiftUI

struct MenuBarContentView: View {
    @ObservedObject var coordinator: AppCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: coordinator.menuBarSymbolName)
                Text(title(for: coordinator.phase))
                    .font(.headline)
            }

            Text(coordinator.statusMessage)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if !coordinator.lastTranscript.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("최근 변환 텍스트")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(coordinator.lastTranscript)
                        .font(.footnote)
                        .lineLimit(3)
                }
            }

            if !coordinator.permissionSnapshot.allGranted {
                PermissionSetupView(
                    snapshot: coordinator.permissionSnapshot,
                    onOpenSettings: coordinator.openPrivacySettings,
                    onRetry: coordinator.requestPermissions
                )
            }

            Divider()

            Button("설정") {
                coordinator.openSettingsWindow()
            }
            Button("권한 새로고침") {
                coordinator.refreshPermissions()
            }
            Button("종료") {
                coordinator.quit()
            }
        }
        .padding(12)
        .frame(width: 320)
    }

    private func title(for phase: AppPhase) -> String {
        switch phase {
        case .idle:
            return "대기 중"
        case .recording:
            return "녹음 중"
        case .transcribing:
            return "변환 중"
        case .inserting:
            return "입력 중"
        case .error:
            return "오류"
        }
    }
}
