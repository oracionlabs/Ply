import SwiftUI

struct OnboardingView: View {
    @ObservedObject var store: SettingsStore
    var onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: Brand.markImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(Brand.name)
                        .font(.largeTitle.weight(.bold))
                    Text(Brand.tagline)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text(Brand.productLine.uppercased())
                        .font(.caption.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(Color(nsColor: Brand.primary))
                }
            }

            Text(L10n.t("Hold %@ to jump between windows — not just apps. Free forever, no account, no tracking.", store.takeoverChord.display))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 10) {
                permissionRow(
                    "Input Monitoring",
                    ok: Permissions.listenEventAllowed,
                    detail: L10n.t("Required for %@", store.takeoverChord.display)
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

            Text(L10n.t("After enabling a permission, use Relaunch %@ from the menu bar.", Brand.name))
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)

            HStack {
                Text(Brand.company)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button(L10n.t("Continue")) { onDone() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .tint(Color(nsColor: Brand.primary))
            }
        }
        .padding(24)
        .frame(width: 500, height: 460)
    }

    private func permissionRow(_ title: String, ok: Bool, detail: String, action: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(ok ? Color(nsColor: Brand.primary) : .secondary)
            VStack(alignment: .leading) {
                Text(L10n.t(title)).fontWeight(.semibold)
                Text(L10n.t(detail)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !ok {
                Button(L10n.t("Enable"), action: action)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.4)))
    }
}
