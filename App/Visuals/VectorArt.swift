import Foundation
import SwiftUI

/// Loads traced vector line art (App/Resources/MouseArt/<shape>.json, made by scripts/vectorize-line-art.swift
/// and scripts/mouse-art/build-art.py) into a `MouseArt`. Paths are stored as straight-line polylines and
/// smoothed into curves here, then scaled into the 300 × 400 diagram space.
enum VectorArt {
    private struct File: Decodable {
        struct Hotspot: Decodable {
            var id: String
            var path: String
            var style: String
            var label: String
            var button: Int?
            /// Optional polygon the part is cut to (for buttons split by a designed seam).
            var clip: String?
        }
        var size: [Double]
        var outline: String
        var strokes: [String]
        var hotspots: [Hotspot]
        struct Fill: Decodable { var path: String; var tone: Double; var metal: Bool?; var ridges: [String]?; var designed: Bool?; var cutout: Bool?; var hidden: Bool? }
        var lines: [String]?
        var fills: [Fill]?
        /// Faceted drawings: keep traced lines exactly straight instead of smoothing them into curves.
        var straight: Bool?
        /// Turns the whole drawing by this many degrees (positive: clockwise), to set how much it leans.
        var rotate: Double?
    }

    @MainActor private static var cache: [String: MouseArt?] = [:]

    static func load(_ name: String) -> MouseArt? {
        MainActor.assumeIsolated {
            if let cached = cache[name] { return cached }
            let art = read(name)
            cache[name] = art
            return art
        }
    }

    private static func read(_ name: String) -> MouseArt? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "MouseArt")
                ?? Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data), file.size.count == 2 else { return nil }
        let scale = min(MouseArt.canvas.width / file.size[0], MouseArt.canvas.height / file.size[1])
        let faceted = file.straight == true
        func path(_ text: String, closed: Bool) -> Path {
            guard faceted else { return VectorArt.path(text, closed: closed) }
            return straight(closed && !text.hasSuffix("Z") ? text + " Z" : text)
        }
        // Turn about the drawing's middle, then shrink a little if the turned mouse would no longer fit.
        let w = file.size[0], h = file.size[1]
        let turn = CGAffineTransform(translationX: w / 2, y: h / 2).rotated(by: (file.rotate ?? 0) * .pi / 180).translatedBy(x: -w / 2, y: -h / 2)
        let turned = path(file.outline, closed: true).applying(turn).boundingRect
        let fit = min(1, w / 2 / max(w / 2 - turned.minX, turned.maxX - w / 2), h / 2 / max(h / 2 - turned.minY, turned.maxY - h / 2))
        let place = turn.concatenating(CGAffineTransform(translationX: -w / 2, y: -h / 2))
            .concatenating(CGAffineTransform(scaleX: fit, y: fit))
            .concatenating(CGAffineTransform(translationX: w / 2, y: h / 2))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
        let outline = path(file.outline, closed: true).applying(place)
        let hotspots = file.hotspots.map { h in
            var shape = path(h.path, closed: true)
            if let clip = h.clip { shape = shape.intersection(straight(clip)) }
            return MouseHotspot(id: h.id, label: h.label, button: h.button, style: style(h.style), path: shape.applying(place))
        }
        let bounds = outline.boundingRect
        return MouseArt(
            silhouette: outline, topFace: outline, contours: [],
            highlight: CGRect(x: bounds.midX, y: bounds.midY - bounds.height * 0.1, width: bounds.width * 0.3, height: bounds.height * 0.35),
            shadow: CGRect(x: bounds.minX + 20, y: bounds.maxY - 30, width: bounds.width - 40, height: 40),
            hotspots: hotspots,
            strokes: file.strokes.map { path($0, closed: false).applying(place) },
            fills: (file.fills ?? []).map { fill in
                var ridges = Path()
                for line in fill.ridges ?? [] { ridges.addPath(path(line, closed: false)) }
                return (path(fill.path, closed: true).applying(place), fill.tone, fill.metal ?? false, ridges.applying(place),
                        fill.designed ?? false, fill.cutout ?? false, fill.hidden ?? false)
            },
            lines: (file.lines ?? []).map { straight($0).applying(place) }
        )
    }

    private static func style(_ name: String) -> MouseHotspot.Style {
        switch name {
        case "shellRegion": .shellRegion
        case "wheel": .wheel
        case "thumbWheel": .thumbWheel
        case "pad": .pad
        default: .button
        }
    }

    /// Straight segments, kept exactly straight (no smoothing).
    static func straight(_ text: String) -> Path {
        var p = Path()
        let t = text.split(separator: " ")
        var i = 0
        while i + 1 < t.count {
            if t[i] == "Z" { p.closeSubpath(); i += 1; continue }
            guard let x = Double(t[i].dropFirst()), let y = Double(t[i + 1]) else { i += 1; continue }
            if t[i].hasPrefix("Q"), i + 3 < t.count, let ex = Double(t[i + 2]), let ey = Double(t[i + 3]) {
                p.addQuadCurve(to: CGPoint(x: ex, y: ey), control: CGPoint(x: x, y: y))
                i += 4
                continue
            }
            if t[i].hasPrefix("M") { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
            i += 2
        }
        if text.hasSuffix("Z") { p.closeSubpath() }
        return p
    }

    /// Parses "M x y L x y ... [Z]" (one or more subpaths) and smooths each subpath into curves.
    static func path(_ text: String, closed: Bool) -> Path {
        var result = Path()
        var points: [CGPoint] = []
        var isClosed = closed
        func flush() {
            if points.count > 2 {
                result.addPath(MouseArt.smooth(points, closed: isClosed))
            } else if points.count == 2 {
                result.move(to: points[0]); result.addLine(to: points[1])
            }
            points = []
            isClosed = closed
        }
        let tokens = text.split(separator: " ")
        var i = 0
        while i < tokens.count {
            let t = tokens[i]
            if t == "Z" { isClosed = true; flush(); i += 1; continue }
            guard let first = t.first, first == "M" || first == "L", i + 1 < tokens.count,
                  let x = Double(t.dropFirst()), let y = Double(tokens[i + 1]) else { i += 1; continue }
            if first == "M" { flush() }
            points.append(CGPoint(x: x, y: y))
            i += 2
        }
        flush()
        return result
    }
}
