import AppKit

for base in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = base * scale
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
      NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }
    let tile = NSBezierPath(
      roundedRect: NSRect(x: 92, y: 92, width: 840, height: 840), xRadius: 193, yRadius: 193)
    NSGradient(starting: rgb(0.02, 0.09, 0.22), ending: rgb(0.08, 0.36, 0.45))!.draw(
      in: tile, angle: 70)
    func line(_ color: NSColor, _ points: [CGPoint], _ width: CGFloat) {
      let path = NSBezierPath()
      path.move(to: points[0])
      for p in points.dropFirst() { path.line(to: p) }
      path.lineWidth = width
      path.lineJoinStyle = .round
      path.lineCapStyle = .round
      color.setStroke()
      path.stroke()
    }
    for y in [310, 455, 600] {
      let h = CGFloat(y)
      line(
        rgb(0.14, CGFloat(y) / 720, 0.77),
        [CGPoint(x: 257, y: h + 70), CGPoint(x: 512, y: h - 52), CGPoint(x: 767, y: h + 70)], 76)
    }
    line(.white, [CGPoint(x: 257, y: 670), CGPoint(x: 512, y: 548), CGPoint(x: 642, y: 610)], 76)
    let star = NSBezierPath()
    star.move(to: .init(x: 731, y: 861))
    for (x, y, a, b) in [
      (855, 737, 731, 737), (731, 613, 731, 737), (607, 737, 731, 737), (731, 861, 731, 737),
    ] {
      star.curve(
        to: .init(x: x, y: y), controlPoint1: .init(x: a, y: b), controlPoint2: .init(x: a, y: b))
    }
    NSColor.white.setFill()
    star.fill()
    let suffix = scale == 2 ? "@2x" : ""
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: ".build/Icon.iconset/icon_\(base)x\(base)\(suffix).png"))
  }
}
