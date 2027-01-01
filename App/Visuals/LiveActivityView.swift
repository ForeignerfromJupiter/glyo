#if DEBUG
import SwiftUI

/// "What's happening right now": the last few things the mouse did and what Glyo did about them.
struct LiveActivityView: View {
    let live: LiveInput
    var emptyText = "Press a button or turn a wheel. What the mouse sends, and what Glyo does with it, shows up here."

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Live", systemImage: "dot.radiowaves.left.and.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if live.events.isEmpty {
                Text(emptyText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(live.events) { event in
                            row(event, age: context.date.timeIntervalSince(event.at))
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func row(_ event: LiveInput.Event, age: TimeInterval) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: event.symbol)
                .frame(width: 18)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.count > 1 ? "\(event.text) ×\(event.count)" : event.text)
                    .font(.callout)
                if let detail = event.detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        // Older entries fade, so the newest one stands out. The text stays readable.
        .opacity(max(0.45, 1 - age / 12))
    }
}
#endif
