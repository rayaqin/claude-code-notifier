// Draws the app icon set and the per-kind banner images, all in one visual language: round-capped
// lines joined by round nodes, one colour, transparent background. The app icon is a minimal neural
// network in neutral grey; each kind is its own symbol (question mark, check, spinner, gauge) built
// from the same lines and nodes, in the kind's colour.
// Usage: swift icons.swift <out dir>   (writes AppIcon.iconset/ and kind-*.png)

import AppKit

func hex(_ value: UInt32) -> NSColor {
  NSColor(
    srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
    blue: CGFloat(value & 0xFF) / 255, alpha: 1)
}

/// Draws in unit coordinates (0...1, y up) scaled to the canvas.
struct Pen {
  let s: CGFloat
  let color: NSColor
  /// Thin strokes vanish at 16/32 px, so small renders get proportionally heavier lines.
  let weight: CGFloat

  func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }

  func node(_ x: CGFloat, _ y: CGFloat, r: CGFloat, alpha: CGFloat = 1) {
    color.withAlphaComponent(alpha).setFill()
    let c = p(x, y)
    let rr = r * s
    NSBezierPath(ovalIn: NSRect(x: c.x - rr, y: c.y - rr, width: 2 * rr, height: 2 * rr)).fill()
  }

  func stroke(_ path: NSBezierPath, width: CGFloat, alpha: CGFloat = 1) {
    color.withAlphaComponent(alpha).setStroke()
    path.lineWidth = width * s * weight
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.stroke()
  }

  func line(_ points: [(CGFloat, CGFloat)], width: CGFloat, alpha: CGFloat = 1) {
    let path = NSBezierPath()
    path.move(to: p(points[0].0, points[0].1))
    for point in points.dropFirst() { path.line(to: p(point.0, point.1)) }
    stroke(path, width: width, alpha: alpha)
  }

  /// A point on a circle, angle in degrees (0 = right, counter-clockwise).
  func onCircle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ degrees: CGFloat) -> (CGFloat, CGFloat) {
    let a = degrees * .pi / 180
    return (cx + r * cos(a), cy + r * sin(a))
  }
}

// The app icon: 3 inputs, 4 hidden, 1 output, every layer fully connected.
func drawNetwork(_ pen: Pen) {
  let layers: [[(CGFloat, CGFloat)]] = [
    [0.3, 0.5, 0.7].map { (0.18, $0) },
    [0.2, 0.4, 0.6, 0.8].map { (0.5, $0) },
    [(0.82, 0.5)],
  ]
  for (from, to) in zip(layers, layers.dropFirst()) {
    for a in from { for b in to { pen.line([a, b], width: 0.018, alpha: 0.55) } }
  }
  for layer in layers.dropLast() { for (x, y) in layer { pen.node(x, y, r: 0.06) } }
  pen.node(0.82, 0.5, r: 0.085)
}

func drawQuestion(_ pen: Pen) {
  let path = NSBezierPath()
  path.move(to: pen.p(0.33, 0.66))
  path.appendArc(withCenter: pen.p(0.5, 0.66), radius: 0.17 * pen.s, startAngle: 180, endAngle: -45, clockwise: true)
  path.curve(to: pen.p(0.5, 0.42), controlPoint1: pen.p(0.56, 0.5), controlPoint2: pen.p(0.5, 0.48))
  pen.stroke(path, width: 0.06)
  pen.node(0.33, 0.66, r: 0.07)
  pen.node(0.5, 0.42, r: 0.07)
  pen.node(0.5, 0.2, r: 0.075)
}

func drawCheck(_ pen: Pen) {
  let points: [(CGFloat, CGFloat)] = [(0.2, 0.5), (0.41, 0.29), (0.8, 0.7)]
  pen.line(points, width: 0.06)
  for (x, y) in points { pen.node(x, y, r: 0.075) }
}

func drawSpinner(_ pen: Pen) {
  let count = 8
  let ring = NSBezierPath(ovalIn: NSRect(x: 0.2 * pen.s, y: 0.2 * pen.s, width: 0.6 * pen.s, height: 0.6 * pen.s))
  pen.stroke(ring, width: 0.018, alpha: 0.35)
  for i in 0..<count {
    let (x, y) = pen.onCircle(0.5, 0.5, 0.3, 90 - CGFloat(i) * 360 / CGFloat(count))
    pen.node(x, y, r: 0.07, alpha: 1 - CGFloat(i) * 0.1)
  }
}

/// A gauge whose arc is a row of nodes, filled up to `filled` (of 0...8), the needle on the last one.
func drawGauge(_ pen: Pen, filled: Int) {
  let (cx, cy, r) = (CGFloat(0.5), CGFloat(0.42), CGFloat(0.32))
  let arc = NSBezierPath()
  arc.appendArc(withCenter: pen.p(cx, cy), radius: r * pen.s, startAngle: 210, endAngle: -30, clockwise: true)
  pen.stroke(arc, width: 0.018, alpha: 0.4)
  let steps = 8
  for i in 0...steps {
    let (x, y) = pen.onCircle(cx, cy, r, 210 - CGFloat(i) * 240 / CGFloat(steps))
    pen.node(x, y, r: 0.055, alpha: i <= filled ? 1 : 0.3)
  }
  let tip = pen.onCircle(cx, cy, r * 0.72, 210 - CGFloat(filled) * 240 / CGFloat(steps))
  pen.line([(cx, cy), tip], width: 0.05)
  pen.node(cx, cy, r: 0.075)
}

func drawCross(_ pen: Pen) {
  pen.line([(0.25, 0.25), (0.75, 0.75)], width: 0.06)
  pen.line([(0.25, 0.75), (0.75, 0.25)], width: 0.06)
  for (x, y) in [(0.25, 0.25), (0.75, 0.75), (0.25, 0.75), (0.75, 0.25)] as [(CGFloat, CGFloat)] {
    pen.node(x, y, r: 0.075)
  }
}

/// The question mark, smaller, inside a ring with a node at the top: a question left waiting.
func drawWaiting(_ pen: Pen) {
  let ring = NSBezierPath(ovalIn: NSRect(x: 0.14 * pen.s, y: 0.14 * pen.s, width: 0.72 * pen.s, height: 0.72 * pen.s))
  pen.stroke(ring, width: 0.025, alpha: 0.45)
  pen.node(0.5, 0.86, r: 0.06)
  let path = NSBezierPath()
  path.move(to: pen.p(0.41, 0.58))
  path.appendArc(withCenter: pen.p(0.5, 0.58), radius: 0.09 * pen.s, startAngle: 180, endAngle: -45, clockwise: true)
  path.curve(to: pen.p(0.5, 0.45), controlPoint1: pen.p(0.53, 0.49), controlPoint2: pen.p(0.5, 0.48))
  pen.stroke(path, width: 0.045)
  pen.node(0.41, 0.58, r: 0.045)
  pen.node(0.5, 0.45, r: 0.045)
  pen.node(0.5, 0.33, r: 0.05)
}

/// The spinner, completed: every node solid, the ring closed, a node in the middle.
func drawComplete(_ pen: Pen) {
  let ring = NSBezierPath(ovalIn: NSRect(x: 0.2 * pen.s, y: 0.2 * pen.s, width: 0.6 * pen.s, height: 0.6 * pen.s))
  pen.stroke(ring, width: 0.03, alpha: 0.7)
  for i in 0..<8 {
    let (x, y) = pen.onCircle(0.5, 0.5, 0.3, 90 - CGFloat(i) * 45)
    pen.node(x, y, r: 0.07)
  }
  pen.node(0.5, 0.5, r: 0.09)
}

let kinds: [String: (NSColor, (Pen) -> Void)] = [
  "needs": (hex(0xF59E0B), drawQuestion),
  "idle": (hex(0xF59E0B), drawWaiting),
  "done": (hex(0x22C55E), drawCheck),
  "working": (hex(0x3B82F6), drawSpinner),
  "finished": (hex(0x3B82F6), drawComplete),
  "context": (hex(0xA855F7), { drawGauge($0, filled: 6) }),
  "compacted": (hex(0xA855F7), { drawGauge($0, filled: 1) }),
  "failed": (hex(0xEF4444), drawCross),
]

func render(size: Int, color: NSColor, draw: (Pen) -> Void) -> Data {
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  draw(Pen(s: CGFloat(size), color: color, weight: size <= 32 ? 1.8 : 1))
  NSGraphicsContext.restoreGraphicsState()
  return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let iconset = out.appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
let grey = hex(0x8E8E93)
for base in [16, 32, 128, 256, 512] {
  try render(size: base, color: grey, draw: drawNetwork)
    .write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
  try render(size: base * 2, color: grey, draw: drawNetwork)
    .write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
for (name, (color, draw)) in kinds {
  try render(size: 256, color: color, draw: draw).write(to: out.appendingPathComponent("kind-\(name).png"))
}
