// Draws Glyo's app icon in code: a white mouse under one arc, on an indigo rounded square.
// Our own art (chosen by Ashik, Nov 20, 2026). Written for Glyo (MIT).
//
//   swift scripts/make-icon.swift appiconset App/Resources/Assets.xcassets/AppIcon.appiconset
//   swift scripts/make-icon.swift png <out.png> [size]
import AppKit
import CoreGraphics

/// macOS icon body: a continuous-corner rounded square, 824 pt wide, inset 100 pt (Apple's icon grid).
func squircle(_ rect: CGRect) -> CGPath {
    let path = CGMutablePath()
    let n = 5.0, a = rect.width / 2, b = rect.height / 2
    for i in 0...360 {
        let t = Double(i) * .pi / 180
        let x = pow(abs(cos(t)), 2 / n) * a * (cos(t) < 0 ? -1 : 1)
        let y = pow(abs(sin(t)), 2 / n) * b * (sin(t) < 0 ? -1 : 1)
        let p = CGPoint(x: rect.midX + x, y: rect.midY + y)
        i == 0 ? path.move(to: p) : path.addLine(to: p)
    }
    path.closeSubpath()
    return path
}

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// The mouse outline (narrow front, wide palm), centred on the origin.
func mousePath(height h: CGFloat) -> CGPath {
    let w = h * 0.66
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 0, y: -h / 2))
    p.addCurve(to: CGPoint(x: w / 2, y: h * 0.04), control1: CGPoint(x: w * 0.4, y: -h / 2), control2: CGPoint(x: w / 2, y: -h * 0.27))
    p.addCurve(to: CGPoint(x: 0, y: h / 2), control1: CGPoint(x: w / 2, y: h * 0.34), control2: CGPoint(x: w * 0.33, y: h / 2))
    p.addCurve(to: CGPoint(x: -w / 2, y: h * 0.04), control1: CGPoint(x: -w * 0.33, y: h / 2), control2: CGPoint(x: -w / 2, y: h * 0.34))
    p.addCurve(to: CGPoint(x: 0, y: -h / 2), control1: CGPoint(x: -w / 2, y: -h * 0.27), control2: CGPoint(x: -w * 0.4, y: -h / 2))
    p.closeSubpath()
    return p
}

/// Draws the icon on a 1024 pt canvas with a top-left origin.
func drawIcon(_ ctx: CGContext) {
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = squircle(body)
    // Background: a drop shadow, one diagonal indigo gradient, and a hairline edge for light and dark Docks.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 28, color: color(0x000000, 0.3))
    ctx.addPath(shape); ctx.setFillColor(color(0x4B3FD9)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [color(0x8C8CFF), color(0x5A4BF0), color(0x3A22B4)] as CFArray, locations: nil)!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 160, y: 120), end: CGPoint(x: 860, y: 920),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
    ctx.addPath(shape); ctx.setStrokeColor(color(0xFFFFFF, 0.14)); ctx.setLineWidth(2); ctx.strokePath()

    // The mouse: flat white, with the wheel as a slot cut through it.
    let center = CGPoint(x: 512, y: 560), h: CGFloat = 470
    ctx.saveGState()
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.translateBy(x: center.x, y: center.y)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: h * 0.05), blur: h * 0.1, color: color(0x1A0E6B, 0.4))
    ctx.addPath(mousePath(height: h)); ctx.setFillColor(color(0xFFFFFF)); ctx.fillPath()
    ctx.restoreGState()
    ctx.setBlendMode(.clear)
    ctx.addPath(CGPath(roundedRect: CGRect(x: -h * 0.045, y: -h * 0.36, width: h * 0.09, height: h * 0.2),
                       cornerWidth: h * 0.045, cornerHeight: h * 0.045, transform: nil))
    ctx.fillPath()
    ctx.endTransparencyLayer()
    ctx.restoreGState()

    // One arc above it: scrolling, and a hint of the action ring.
    ctx.setLineCap(.round)
    ctx.addArc(center: center, radius: 330, startAngle: -.pi * 0.8, endAngle: -.pi * 0.2, clockwise: false)
    ctx.setStrokeColor(color(0xFFFFFF, 0.85)); ctx.setLineWidth(40); ctx.strokePath()
}

func render(size: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    let scale = CGFloat(size) / 1024
    ctx.translateBy(x: 0, y: CGFloat(size)); ctx.scaleBy(x: scale, y: -scale)
    drawIcon(ctx)
    return ctx.makeImage()!
}

func write(_ image: CGImage, to path: String) {
    let rep = NSBitmapImageRep(cgImage: image)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "png" where args.count >= 2:
    write(render(size: args.count > 2 ? Int(args[2])! : 1024), to: args[1])
case "appiconset" where args.count >= 2:
    let dir = args[1]
    try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    var images: [String] = []
    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
            write(render(size: points * scale), to: "\(dir)/\(name)")
            images.append(#"    { "idiom" : "mac", "size" : "\#(points)x\#(points)", "scale" : "\#(scale)x", "filename" : "\#(name)" }"#)
        }
    }
    let contents = "{\n  \"images\" : [\n" + images.joined(separator: ",\n") + "\n  ],\n  \"info\" : { \"author\" : \"xcode\", \"version\" : 1 }\n}\n"
    try! contents.write(toFile: "\(dir)/Contents.json", atomically: true, encoding: .utf8)
default:
    print("usage: make-icon.swift appiconset <dir> | png <out.png> [size]")
}
