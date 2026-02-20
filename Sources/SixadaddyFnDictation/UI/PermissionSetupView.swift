import SwiftUI

struct PermissionSetupView: View {
    let snapshot: PermissionSnapshot
    let onOpenSettings: () -> Void
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("필수 권한 필요")
                .font(.caption.weight(.semibold))

            permissionLine("마이크", granted: snapshot.microphone)
            permissionLine("손쉬운 사용", granted: snapshot.accessibility)
            permissionLine("입력 모니터링", granted: snapshot.inputMonitoring)

            HStack(spacing: 8) {
                Button("개인정보 설정 열기") {
                    onOpenSettings()
                }
                Button("다시 확인") {
                    onRetry()
                }
            }
            .buttonStyle(.bordered)
            .padding(.top, 4)
        }
        .padding(8)
        .background(Color.orange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func permissionLine(_ title: String, granted: Bool) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: granted ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(granted ? .green : .red)
        }
        .font(.caption)
    }
}
