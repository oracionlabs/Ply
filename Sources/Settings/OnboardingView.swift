import SwiftUI

struct OnboardingView: View {
    @ObservedObject var store: SettingsStore
    var onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Welcome to Ply")
                .font(.largeTitle.weight(.bold))
            Text("Windows-style window switching for Mac. No tracking.")
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                permissionRow(
                    "Input Monitoring",
                    ok: Permissions.listenEventAllowed,
                    detail: "Required for ⌘Tab"
                ) {
                    Permissions.requestListenEvent()
                    Permissions.openListenEventSettings()
                }
                permissionRow(
                    "Accessibility",
                    ok: Permissions.accessibilityTrusted,
                    detail: "Focus the exact window"
                ) {
                    Permissions.requestAccessibility()
                    Permissions.openAccessibilitySettings()
                }
                permissionRow(
                    "Screen Recording",
                    ok: Permissions.screenCaptureAllowed,
                    detail: "Live thumbnails"
                ) {
                    Permissions.requestScreenCapture()
                    Permissions.openScreenCaptureSettings()
                }
            }

            Text("After enabling a permission, use Relaunch Ply from the menu bar.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            HStack {
                Spacer()
                Button("Continue") { onDone() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 460, height: 400)
    }

    private func permissionRow(_ title: String, ok: Bool, detail: String, action: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(ok ? .green : .secondary)
            VStack(alignment: .leading) {
                Text(title).fontWeight(.semibold)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !ok {
                Button("Enable", action: action)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.4)))
    }
}
