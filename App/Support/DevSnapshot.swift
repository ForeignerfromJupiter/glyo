#if DEBUG
import AppKit
import os

private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "app")

/// Developer shortcut for README screenshots: `-GlyoSnapshot /path/shot.png` saves a picture of Glyo's own
/// biggest visible window after a few seconds, then quits. `-GlyoSnapshotWindow ring` picks the action ring
/// panel instead. An app may always draw its own windows, so this needs no screen-recording permission.
@MainActor
enum DevSnapshot {
    static func scheduleIfAsked() {
        guard let path = UserDefaults.standard.string(forKey: "GlyoSnapshot") else { return }
        let wantsRing = UserDefaults.standard.string(forKey: "GlyoSnapshotWindow") == "ring"
        let delay = UserDefaults.standard.double(forKey: "GlyoSnapshotDelay")
        DispatchQueue.main.asyncAfter(deadline: .now() + (delay > 0 ? delay : 4)) {
            let windows = NSApp.windows.filter { $0.isVisible && ($0 is NSPanel) == wantsRing }
            guard let window = windows.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }),
                  let view = window.contentView?.superview ?? window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                log.error("Snapshot: no window to draw")
                NSApp.terminate(nil)
                return
            }
            // Frosted (vibrant) areas don't draw into a cached picture, so give them a plain fill first.
            if !wantsRing { fillVibrancy(in: view, appearance: window.effectiveAppearance) }
            view.cacheDisplay(in: view.bounds, to: rep)
            let image = wantsRing ? rep : framed(rep, scale: window.backingScaleFactor)
            do {
                try image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                log.notice("Snapshot saved: \(path, privacy: .public)")
            } catch {
                log.error("Snapshot failed: \(error.localizedDescription, privacy: .public)")
            }
            NSApp.terminate(nil)
        }
    }

    private static func fillVibrancy(in view: NSView, appearance: NSAppearance) {
        if let effect = view as? NSVisualEffectView {
            var color = CGColor(gray: 0.92, alpha: 1)
            appearance.performAsCurrentDrawingAppearance {
                color = (appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                    ? NSColor(white: 0.17, alpha: 1) : NSColor(white: 0.925, alpha: 1)).cgColor
            }
            effect.wantsLayer = true
            effect.layer?.backgroundColor = color
        }
        view.subviews.forEach { fillVibrancy(in: $0, appearance: appearance) }
    }

    /// Rounded window corners, a thin edge and a soft shadow on a transparent margin, like a macOS screenshot.
    private static func framed(_ rep: NSBitmapImageRep, scale: CGFloat) -> NSBitmapImageRep {
        let w = CGFloat(rep.pixelsWide), h = CGFloat(rep.pixelsHigh)
        let margin = 40 * scale, radius = 10 * scale
        let size = CGSize(width: w + margin * 2, height: h + margin * 2)
        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let cg = rep.cgImage else { return rep }
        let rect = CGRect(x: margin, y: margin, width: w, height: h)
        let shape = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -8 * scale), blur: 28 * scale, color: CGColor(gray: 0, alpha: 0.28))
        ctx.addPath(shape); ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(shape); ctx.clip()
        ctx.draw(cg, in: rect)
        ctx.restoreGState()
        ctx.addPath(shape); ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.18)); ctx.setLineWidth(1 * scale); ctx.strokePath()
        guard let out = ctx.makeImage() else { return rep }
        return NSBitmapImageRep(cgImage: out)
    }
}
#endif
