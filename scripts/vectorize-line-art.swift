// Turns a line drawing (light lines on a dark background, PNG) into vector art for Glide's mouse diagrams.
//
//   swift scripts/vectorize-line-art.swift <in.png> <out.json> [debug.png] [gap]
//
// Output JSON:
//   size:     [width, height] of the source drawing
//   strokes:  every line as a centerline polyline (thinned, traced, simplified), in SVG path syntax
//   regions:  every enclosed area (buttons, wheel, shell parts) as a closed outline, numbered
//   outline:  the outer silhouette
// The debug PNG shows each region's number, so regions can be named by hand (see scripts/mouse-art/*.labels.json).
//
// Written for Glide (MIT). Standard image-processing steps only: threshold, Zhang-Suen thinning,
// polyline tracing, Ramer-Douglas-Peucker simplification, flood-fill regions, Moore boundary tracing.

import AppKit
import CoreGraphics
import Foundation

let args = CommandLine.arguments
guard args.count >= 3 else {
    print("usage: vectorize-line-art.swift <in.png> <out.json> [debug.png] [gap px, default 2] [simplify px, default 0.45; larger keeps faceted shapes straight]")
    exit(1)
}

/// How far a simplified line may stray from the traced pixels. Faceted drawings use more, so flat sides stay flat.
let simplify = args.count > 5 ? CGFloat(Double(args[5]) ?? 0.45) : 0.45

// MARK: Load

guard let image = NSImage(contentsOfFile: args[1]), let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    print("can't read \(args[1])"); exit(1)
}
let W = cg.width, H = cg.height
var gray = [UInt8](repeating: 0, count: W * H)
let ctx = CGContext(data: &gray, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
// CGContext rows go bottom-up when read this way? The buffer's first row is the top row of the image.

@inline(__always) func idx(_ x: Int, _ y: Int) -> Int { y * W + x }
var line = gray.map { $0 > 100 }   // line pixels

// Close one-pixel gaps in lines so outlines stay closed.
var closed = line
for y in 1..<(H - 1) {
    for x in 1..<(W - 1) where !line[idx(x, y)] {
        if (line[idx(x - 1, y)] && line[idx(x + 1, y)]) || (line[idx(x, y - 1)] && line[idx(x, y + 1)]) { closed[idx(x, y)] = true }
    }
}
line = closed

// MARK: Regions (enclosed areas)

// For finding regions only, thicken lines (2 px by default, or the 4th argument) so breaks in an outline
// don't let a region leak out. Drawings with bigger breaks need a bigger value.
let gap = args.count >= 5 ? max(1, Int(args[4]) ?? 2) : 2
let strokeMask = line
var thick = line
for y in gap..<(H - gap) {
    for x in gap..<(W - gap) where line[idx(x, y)] {
        for dy in -gap...gap { for dx in -gap...gap where dx * dx + dy * dy <= gap * gap + 1 { thick[idx(x + dx, y + dy)] = true } }
    }
}
line = thick

// The silhouette, found with much stronger gap closing (12 px): flood the background from the image border
// around heavily thickened lines, then shrink it back. Everything outside it becomes a wall, so a break in
// the outer outline can't let an inside part leak into the background.
func dilate(_ m: [Bool], _ r: Int) -> [Bool] {
    var out = m
    var offsets: [(Int, Int)] = []
    for dy in -r...r { for dx in -r...r where dx * dx + dy * dy <= r * r { offsets.append((dx, dy)) } }
    for y in 0..<H { for x in 0..<W where m[idx(x, y)] {
        for (dx, dy) in offsets { let nx = x + dx, ny = y + dy; if nx >= 0, ny >= 0, nx < W, ny < H { out[idx(nx, ny)] = true } }
    } }
    return out
}
let wallRadius = 12
let bigLines = dilate(strokeMask, wallRadius)
var outsideBig = [Bool](repeating: false, count: W * H)
var stackB: [Int] = []
for x in 0..<W { for y in [0, H - 1] where !bigLines[idx(x, y)] { outsideBig[idx(x, y)] = true; stackB.append(idx(x, y)) } }
for y in 0..<H { for x in [0, W - 1] where !bigLines[idx(x, y)] && !outsideBig[idx(x, y)] { outsideBig[idx(x, y)] = true; stackB.append(idx(x, y)) } }
while let p = stackB.popLast() {
    let x = p % W, y = p / W
    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
        let nx = x + dx, ny = y + dy
        guard nx >= 0, ny >= 0, nx < W, ny < H else { continue }
        let q = idx(nx, ny)
        if !bigLines[q] && !outsideBig[q] { outsideBig[q] = true; stackB.append(q) }
    }
}
let outsideTrue = dilate(outsideBig, wallRadius - 1)   // back to roughly the outline's centre
for i in 0..<(W * H) where outsideTrue[i] && !strokeMask[i] { line[i] = true }   // wall outside the silhouette
// Keep a one-pixel channel open along the image border, so "outside" is still one region touching the border.
for x in 0..<W { line[idx(x, 0)] = false; line[idx(x, H - 1)] = false }
for y in 0..<H { line[idx(0, y)] = false; line[idx(W - 1, y)] = false }

var label = [Int32](repeating: -1, count: W * H)
var regionSizes: [Int] = []
var regionTouchesBorder: [Bool] = []
for start in 0..<(W * H) where !line[start] && label[start] == -1 {
    let id = Int32(regionSizes.count)
    var stack = [start]
    label[start] = id
    var size = 0
    var border = false
    while let p = stack.popLast() {
        size += 1
        let x = p % W, y = p / W
        if x == 0 || y == 0 || x == W - 1 || y == H - 1 { border = true }
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            let nx = x + dx, ny = y + dy
            guard nx >= 0, ny >= 0, nx < W, ny < H else { continue }
            let q = idx(nx, ny)
            if !line[q] && label[q] == -1 { label[q] = id; stack.append(q) }
        }
    }
    regionSizes.append(size)
    regionTouchesBorder.append(border)
}

// Grow regions into the line pixels (breadth first), so neighbouring regions meet in the middle of a line.
// Everything outside the silhouette belongs to the background, so nothing grows out there.
var grown = label
let backgroundID = Int32(regionTouchesBorder.firstIndex(of: true) ?? 0)
for i in 0..<(W * H) where outsideTrue[i] { grown[i] = backgroundID }
var frontier: [Int] = (0..<(W * H)).filter { grown[$0] >= 0 }
while !frontier.isEmpty {
    var next: [Int] = []
    for p in frontier {
        let x = p % W, y = p / W
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            let nx = x + dx, ny = y + dy
            guard nx >= 0, ny >= 0, nx < W, ny < H else { continue }
            let q = idx(nx, ny)
            if grown[q] == -1 { grown[q] = grown[p]; next.append(q) }
        }
    }
    frontier = next
}

// Pixels on a border between two regions, widened a little: strokes lying along these are just the
// region edges again, which are drawn from the regions themselves.
var nearEdge = [Bool](repeating: false, count: W * H)
for y in 1..<(H - 1) {
    for x in 1..<(W - 1) {
        // Only borders between real parts count; tiny regions (gaps between wheel ridges) don't.
        func kept(_ p: Int) -> Int32 { let l = grown[p]; return l >= 0 && regionSizes[Int(l)] > 120 ? l : -2 }
        let l = kept(idx(x, y)), r = kept(idx(x + 1, y)), d = kept(idx(x, y + 1))
        if l != -2 && ((r != -2 && l != r) || (d != -2 && l != d)) {
            for dy in -4...4 { for dx in -4...4 where x + dx >= 0 && y + dy >= 0 && x + dx < W && y + dy < H { nearEdge[idx(x + dx, y + dy)] = true } }
        }
    }
}

// MARK: Boundary tracing (Moore neighbourhood)

func boundary(of id: Int32, in map: [Int32]) -> [CGPoint] {
    guard let start = (0..<(W * H)).first(where: { map[$0] == id }) else { return [] }
    let dirs = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]
    func inside(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < W && y < H && map[idx(x, y)] == id }
    var x = start % W, y = start / W
    let sx = x, sy = y
    var dir = 6
    var points: [CGPoint] = []
    var steps = 0
    repeat {
        points.append(CGPoint(x: x, y: y))
        var found = false
        for k in 0..<8 {
            let d = (dir + 6 + k) % 8
            let nx = x + dirs[d].0, ny = y + dirs[d].1
            if inside(nx, ny) { x = nx; y = ny; dir = d; found = true; break }
        }
        steps += 1
        if !found { break }
    } while !(x == sx && y == sy) && steps < W * H
    return points
}

// MARK: Simplify (Ramer-Douglas-Peucker)

func rdp(_ pts: [CGPoint], _ eps: CGFloat) -> [CGPoint] {
    guard pts.count > 2 else { return pts }
    let a = pts.first!, b = pts.last!
    var maxD: CGFloat = 0, index = 0
    let dx = b.x - a.x, dy = b.y - a.y
    let len = max(hypot(dx, dy), 0.0001)
    for i in 1..<(pts.count - 1) {
        let d = abs(dy * pts[i].x - dx * pts[i].y + b.x * a.y - b.y * a.x) / len
        if d > maxD { maxD = d; index = i }
    }
    if maxD <= eps { return [a, b] }
    let left = rdp(Array(pts[...index]), eps), right = rdp(Array(pts[index...]), eps)
    return left.dropLast() + right
}

func closedRDP(_ pts: [CGPoint], _ eps: CGFloat) -> [CGPoint] {
    guard pts.count > 8 else { return pts }
    let half = pts.count / 2
    return rdp(Array(pts[0...half]), eps).dropLast() + rdp(Array(pts[half...]) + [pts[0]], eps).dropLast()
}

/// Gaussian smoothing along a contour: removes the pixel staircase while keeping the shape.
func smoothed(_ pts: [CGPoint], sigma: CGFloat, closed: Bool) -> [CGPoint] {
    let n = pts.count
    guard n > 4, sigma > 0 else { return pts }
    let radius = Int((sigma * 3).rounded(.up))
    let weights = (-radius...radius).map { exp(-CGFloat($0 * $0) / (2 * sigma * sigma)) }
    return (0..<n).map { i in
        var sx: CGFloat = 0, sy: CGFloat = 0, sw: CGFloat = 0
        for (k, w) in zip(-radius...radius, weights) {
            var j = i + k
            if closed { j = (j % n + n) % n } else if j < 0 || j >= n { continue }
            sx += pts[j].x * w; sy += pts[j].y * w; sw += w
        }
        return CGPoint(x: sx / sw, y: sy / sw)
    }
}

func svg(_ pts: [CGPoint], closed: Bool) -> String {
    guard let first = pts.first else { return "" }
    var s = String(format: "M%.1f %.1f", first.x, first.y)
    for p in pts.dropFirst() { s += String(format: " L%.1f %.1f", p.x, p.y) }
    return closed ? s + " Z" : s
}

// MARK: Strokes: thin the lines to one pixel (Zhang-Suen), then trace polylines

var skel = strokeMask
func neighbours(_ x: Int, _ y: Int, _ m: [Bool]) -> [Bool] {
    [m[idx(x, y - 1)], m[idx(x + 1, y - 1)], m[idx(x + 1, y)], m[idx(x + 1, y + 1)],
     m[idx(x, y + 1)], m[idx(x - 1, y + 1)], m[idx(x - 1, y)], m[idx(x - 1, y - 1)]]
}
var changed = true
while changed {
    changed = false
    for pass in 0..<2 {
        var remove: [Int] = []
        for y in 1..<(H - 1) {
            for x in 1..<(W - 1) where skel[idx(x, y)] {
                let n = neighbours(x, y, skel)
                let b = n.filter { $0 }.count
                guard b >= 2, b <= 6 else { continue }
                var a = 0
                for i in 0..<8 where !n[i] && n[(i + 1) % 8] { a += 1 }
                guard a == 1 else { continue }
                let (p2, p4, p6, p8) = (n[0], n[2], n[4], n[6])
                if pass == 0 { guard !(p2 && p4 && p6), !(p4 && p6 && p8) else { continue } }
                else { guard !(p2 && p4 && p8), !(p2 && p6 && p8) else { continue } }
                remove.append(idx(x, y))
            }
        }
        for p in remove { skel[p] = false }
        if !remove.isEmpty { changed = true }
    }
}

var visited = [Bool](repeating: false, count: W * H)
func skelNeighbours(_ p: Int) -> [Int] {
    let x = p % W, y = p / W
    var r: [Int] = []
    for dy in -1...1 { for dx in -1...1 where !(dx == 0 && dy == 0) {
        let nx = x + dx, ny = y + dy
        if nx >= 0, ny >= 0, nx < W, ny < H, skel[idx(nx, ny)] { r.append(idx(nx, ny)) }
    } }
    return r
}
var strokes: [String] = []
func trace(from start: Int) {
    var path = [start]
    visited[start] = true
    var current = start
    while let next = skelNeighbours(current).first(where: { !visited[$0] }) {
        visited[next] = true
        path.append(next)
        current = next
    }
    guard path.count >= 18 else { return }   // drop specks and hairs
    let onEdge = path.filter { nearEdge[$0] }.count
    guard Double(onEdge) / Double(path.count) < 0.6 else { return }   // a region edge, drawn elsewhere
    let pts = path.map { CGPoint(x: $0 % W, y: $0 / W) }
    strokes.append(svg(rdp(smoothed(pts, sigma: 2.0, closed: false), simplify), closed: false))
}
// Start at line ends and junctions first, then whatever loops remain.
let all = (0..<(W * H)).filter { skel[$0] }
for p in all where !visited[p] && skelNeighbours(p).count != 2 { trace(from: p) }
for p in all where !visited[p] { trace(from: p) }

// MARK: Output

var regions: [[String: Any]] = []
for (i, size) in regionSizes.enumerated() where !regionTouchesBorder[i] && size > 120 {
    let pts = closedRDP(smoothed(boundary(of: Int32(i), in: grown), sigma: 2.2, closed: true), simplify)
    let xs = pts.map(\.x), ys = pts.map(\.y)
    regions.append(["id": i, "area": size, "center": [((xs.min()! + xs.max()!) / 2).rounded(), ((ys.min()! + ys.max()!) / 2).rounded()],
                    "path": svg(pts, closed: true)])
}
// The silhouette: everything inside the wall.
let body = outsideTrue.map { $0 ? Int32(0) : Int32(1) }
let outline = closedRDP(smoothed(boundary(of: 1, in: body), sigma: 2.2, closed: true), simplify)

let json: [String: Any] = ["size": [W, H], "strokes": strokes, "regions": regions, "outline": svg(outline, closed: true)]
let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
try data.write(to: URL(fileURLWithPath: args[2]))
print("strokes \(strokes.count), regions \(regions.count)")

// MARK: Debug image: regions tinted, with their numbers

if args.count >= 4 {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.black.setFill()
    NSRect(x: 0, y: 0, width: W, height: H).fill()
    let flip = NSAffineTransform()
    flip.translateX(by: 0, yBy: CGFloat(H))
    flip.scaleX(by: 1, yBy: -1)
    flip.concat()
    for (n, r) in regions.enumerated() {
        NSColor(hue: (CGFloat(n) * 0.137).truncatingRemainder(dividingBy: 1), saturation: 0.6, brightness: 0.55, alpha: 1).setFill()
        let path = NSBezierPath()
        path.windingRule = .evenOdd
        let parts = (r["path"] as! String).split(separator: " ")
        var i = 0
        while i < parts.count {
            let t = parts[i]
            if t.hasPrefix("M") || t.hasPrefix("L") {
                let p = NSPoint(x: Double(t.dropFirst())!, y: Double(parts[i + 1])!)
                if t.hasPrefix("M") { path.move(to: p) } else { path.line(to: p) }
                i += 2
            } else { path.close(); i += 1 }
        }
        path.fill()
    }
    NSColor.white.setStroke()
    for s in strokes {
        let path = NSBezierPath()
        let parts = s.split(separator: " ")
        var i = 0
        while i < parts.count {
            let t = parts[i]
            let p = NSPoint(x: Double(t.dropFirst())!, y: Double(parts[i + 1])!)
            if t.hasPrefix("M") { path.move(to: p) } else { path.line(to: p) }
            i += 2
        }
        path.lineWidth = 2
        path.stroke()
    }
    for r in regions {
        let c = r["center"] as! [CGFloat]
        let text = "\(r["id"]!)" as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 26), .foregroundColor: NSColor.yellow,
                                                    .strokeColor: NSColor.black, .strokeWidth: -3]
        // Undo the flip for text.
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform()
        t.translateX(by: c[0], yBy: c[1])
        t.scaleX(by: 1, yBy: -1)
        t.concat()
        text.draw(at: NSPoint(x: -12, y: -12), withAttributes: attrs)
        NSGraphicsContext.restoreGraphicsState()
    }
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[3]))
}
