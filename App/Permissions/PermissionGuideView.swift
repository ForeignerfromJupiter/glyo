#if DEBUG
import SwiftUI

/// First-run permission guide. Each row updates live as permissions are granted.
struct PermissionGuideView: View {
    let monitor: PermissionMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Glyo needs two permissions")
                    .font(.title2.weight(.semibold))
                Text("Glyo changes how your mouse scrolls and clicks, so macOS asks you to allow it first. Nothing is recorded or sent anywhere.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 12) {
                PermissionRow(
                    title: "Accessibility",
                    detail: "Lets Glyo adjust scrolling and clicks.",
                    granted: monitor.accessibility,
                    asked: monitor.requested.contains(.accessibility),
                    action: { monitor.request(.accessibility) }
                )
                PermissionRow(
                    title: "Input Monitoring",
                    detail: "Lets Glyo tell which mouse sent each event.",
                    granted: monitor.inputMonitoring,
                    asked: monitor.requested.contains(.inputMonitoring),
                    action: { monitor.request(.inputMonitoring) }
                )
            }

            Group {
                if monitor.allGranted {
                    Label("All set. Glyo is active.", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Click **Allow…**, then turn on Glyo in the list macOS shows. This window notices by itself, so you don't need to restart.")
                            .foregroundStyle(.secondary)
                        if !monitor.requested.isEmpty {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("Glyo not in the list? Click **+** under the list and choose Glyo, or drag Glyo into the list.")
                                    .foregroundStyle(.secondary)
                                Button("Show Glyo in Finder") { monitor.revealAppInFinder() }
                                    .controlSize(.small)
                            }
                        }
                    }
                }
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(28)
        .frame(width: 540)
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    /// Whether Glyo has already asked macOS. First click asks, later clicks open System Settings.
    let asked: Bool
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
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if granted {
                Text("Allowed").foregroundStyle(.secondary)
            } else {
                Button(asked ? "Open System Settings" : "Allow…", action: action)
                    .buttonStyle(.borderedProminent)
                    .fixedSize()
            }
        }
        .padding(14)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .accessibilityValue(granted ? "Allowed" : "Not allowed yet")
    }
}
#endif
