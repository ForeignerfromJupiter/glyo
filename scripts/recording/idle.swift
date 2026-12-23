import CoreGraphics
let i = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!)
let p = CGEvent(source: nil)!.location
print(Int(i), Int(p.x), Int(p.y))
