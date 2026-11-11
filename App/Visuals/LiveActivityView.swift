import SwiftUI

/// "What's happening right now": the last few things the mouse did and what Glide did about them.
struct LiveActivityView: View {
    let live: LiveInput
    var emptyText = "Press a button or turn a wheel. What the mouse sends, and what Glide does with it, shows up here."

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

/// The diagram plus a caption saying what's selected and what's pressed, and the live feed.
struct LiveMouseView: View {
    let layout: MouseLayout
    let live: LiveInput
    var selected: String?
    var onSelect: ((MouseHotspot) -> Void)?
    var showsFeed = true
    /// Which drawn control a button number belongs to on this mouse (from its device file).
    var controlForButton: (Int) -> String? = ButtonNames.controlID(for:)

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(spacing: 8) {
                MouseDiagram(layout: layout, selected: selected, pressed: pressedIDs, wheelPulse: live.wheelPulse, onSelect: onSelect)
                    .frame(maxWidth: 260, maxHeight: 340)
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 220)
            }
            if showsFeed {
                LiveActivityView(live: live)
                    .frame(minWidth: 200, maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .onAppear { live.watch() }
        .onDisappear { live.unwatch() }
    }

    private var pressedIDs: Set<String> {
        Set(live.pressedButtons.compactMap { button in
            controlForButton(button).flatMap { id in
                layout.hotspots.contains(where: { $0.id == id }) ? id : nil
            }
        })
    }

    private var caption: String {
        if let pressed = live.pressedButtons.sorted().first {
            return "Pressing: \(ButtonNames.name(for: pressed))"
        }
        if let selected, let spot = layout.hotspots.first(where: { $0.id == selected }) {
            return "Editing: \(spot.label)"
        }
        return onSelect == nil ? "" : "Click a part of the mouse, or press a real button, to edit it."
    }
}
