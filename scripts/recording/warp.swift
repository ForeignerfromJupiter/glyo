import CoreGraphics
let a = CommandLine.arguments.compactMap(Double.init); CGWarpMouseCursorPosition(CGPoint(x: a[0], y: a[1]))
