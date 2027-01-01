#if DEBUG
import SwiftUI

/// Where the selected ring and the docked editor sit, so the Buttons page can join them with a line.
struct ConnectorAnchors: PreferenceKey {
    var ring: Anchor<CGPoint>?
    var panel: Anchor<CGRect>?

    static let defaultValue = ConnectorAnchors()

    static func reduce(value: inout ConnectorAnchors, nextValue: () -> ConnectorAnchors) {
        let next = nextValue()
        value.ring = value.ring ?? next.ring
        value.panel = value.panel ?? next.panel
    }
}

/// A glowing curve from the selected button's ring to the editor, ending in a notch that grows out of the
/// panel's edge, so the panel reads as coming from that button. It draws itself in once the panel has
/// slid into place, and redraws whenever you switch buttons.
struct EditorConnector: View {
    let anchors: ConnectorAnchors
    /// Changes when another button is opened, to replay the draw-in.
    let key: Int?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            if let ringAnchor = anchors.ring, let panelAnchor = anchors.panel {
                let ring = proxy[ringAnchor]
                let panel = proxy[panelAnchor]
                let notch: CGFloat = 10
                let y = min(max(ring.y, panel.minY + 36), panel.maxY - 36)
                let tip = CGPoint(x: panel.minX - notch, y: y)
                let start = CGPoint(x: ring.x + 11, y: ring.y)
                let curve = ConnectorCurve(start: start, end: tip)

                ZStack {
                    // Notch: a small arrow of the panel's own material, pointing back at the button.
                    NotchShape(edgeX: panel.minX + 1, y: y, depth: notch)
                        .fill(.regularMaterial)
                        .overlay(NotchShape(edgeX: panel.minX + 1, y: y, depth: notch, open: true)
                            .stroke(Color.primary.opacity(0.1), lineWidth: 1))
                        .opacity(progress > 0.9 ? 1 : 0)

                    curve
                        .trim(from: 0, to: progress)
                        .stroke(Color.accentColor.opacity(0.35), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .blur(radius: 4)
                    curve
                        .trim(from: 0, to: progress)
                        .stroke(LinearGradient(colors: [Color.accentColor, Color.accentColor.opacity(0.75)],
                                               startPoint: .leading, endPoint: .trailing),
                                style: StrokeStyle(lineWidth: 1.75, lineCap: .round))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { draw() }
        .onChange(of: key) { _, _ in draw() }
    }

    private func draw() {
        guard !reduceMotion else { progress = 1; return }
        progress = 0
        // Wait for the panel to finish sliding in, then draw from the button outwards.
        withAnimation(.easeOut(duration: 0.35).delay(0.3)) { progress = 1 }
    }
}

/// An S-curve that leaves the ring sideways and arrives level with the notch.
private struct ConnectorCurve: Shape {
    let start: CGPoint
    let end: CGPoint

    func path(in _: CGRect) -> Path {
        var p = Path()
        p.move(to: start)
        let midX = start.x + (end.x - start.x) * 0.55
        p.addCurve(to: end, control1: CGPoint(x: midX, y: start.y), control2: CGPoint(x: midX, y: end.y))
        return p
    }
}

/// The little arrow on the panel's left edge. `open` leaves out the side that touches the panel, for the outline.
private struct NotchShape: Shape {
    let edgeX: CGFloat
    let y: CGFloat
    let depth: CGFloat
    var open = false

    func path(in _: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: edgeX, y: y - depth))
        p.addQuadCurve(to: CGPoint(x: edgeX - depth, y: y), control: CGPoint(x: edgeX - depth * 0.45, y: y - depth * 0.35))
        p.addQuadCurve(to: CGPoint(x: edgeX, y: y + depth), control: CGPoint(x: edgeX - depth * 0.45, y: y + depth * 0.35))
        if !open { p.closeSubpath() }
        return p
    }
}
#endif
