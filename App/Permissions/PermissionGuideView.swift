import SwiftUI

/// First-run permission guide. Each row updates live as permissions are granted.
struct PermissionGuideView: View {
    let monitor: PermissionMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Glide needs two permissions")
                    .font(.title2.weight(.semibold))
                Text("Glide changes how your mouse scrolls and clicks, so macOS asks you to allow it first. Nothing is recorded or sent anywhere.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 12) {
                PermissionRow(
                    title: "Accessibility",
                    detail: "Lets Glide adjust scrolling and clicks.",
                    granted: monitor.accessibility,
                    action: { monitor.request(.accessibility) }
                )
                PermissionRow(
                    title: "Input Monitoring",
                    detail: "Lets Glide tell which mouse sent each event.",
                    granted: monitor.inputMonitoring,
                    action: { monitor.request(.inputMonitoring) }
                )
            }

            Group {
                if monitor.allGranted {
                    Label("All set. Glide is active.", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                } else {
                    Text("Turn on Glide in each list. This window notices by itself, so you don't need to restart.")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(28)
        .frame(width: 480)
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let action: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            // Shape and text both carry the state, never color alone (PRD accessibility).
            Image(systemName: granted ? "checkmark.circle.fill" : "circle.dashed")
                .font(.title2)
                .foregroundStyle(granted ? .green : .secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Text("Allowed").foregroundStyle(.secondary)
            } else {
                Button("Open System Settings", action: action)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .accessibilityValue(granted ? "Allowed" : "Not allowed yet")
    }
}
