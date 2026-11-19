// Génère Resources/AppIcon.icns : un sablier doré sur fond nuit et violet
// (le temps qui s'écoule : créneaux horaires et mode Attente).
//
//   swift scripts/make-icon.swift
//
import AppKit

let canvas: CGFloat = 1024

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

let tileTop = color(0x4C3BCF)
let tileBottom = color(0x1B1446)
let gold = color(0xFFC857)
let goldDark = color(0xF29E3D)
let cream = color(0xFFF4E0)

func stroke(_ path: NSBezierPath, _ c: NSColor, _ width: CGFloat) {
    path.lineWidth = width
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    c.setStroke()
    path.stroke()
}

func drawIcon(in ctx: CGContext) {
    // Repère : origine en bas à gauche, unités de la grille 1024.

    // 1. Carré arrondi (grille Apple : 824 × 824 centré, rayon ≈ 185) avec ombre portée.
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    tileBottom.setFill()
    tilePath.fill()
    ctx.restoreGState()

    ctx.saveGState()
    tilePath.addClip()
    NSGradient(starting: tileTop, ending: tileBottom)!.draw(in: tile, angle: -90)
    // Léger reflet en haut.
    NSGradient(starting: NSColor.white.withAlphaComponent(0.16), ending: NSColor.white.withAlphaComponent(0))!
        .draw(in: NSRect(x: tile.minX, y: tile.midY, width: tile.width, height: tile.height / 2), angle: -90)
    ctx.restoreGState()

    // 2. Les deux ampoules du sablier (étranglement au centre, x = 490…534).
    let glassTop = NSBezierPath()
    glassTop.move(to: NSPoint(x: 340, y: 760))
    glassTop.curve(to: NSPoint(x: 490, y: 520), controlPoint1: NSPoint(x: 340, y: 620), controlPoint2: NSPoint(x: 490, y: 600))
    glassTop.line(to: NSPoint(x: 534, y: 520))
    glassTop.curve(to: NSPoint(x: 684, y: 760), controlPoint1: NSPoint(x: 534, y: 600), controlPoint2: NSPoint(x: 684, y: 620))
    glassTop.close()

    let glassBottom = NSBezierPath()
    glassBottom.move(to: NSPoint(x: 340, y: 260))
    glassBottom.curve(to: NSPoint(x: 490, y: 500), controlPoint1: NSPoint(x: 340, y: 400), controlPoint2: NSPoint(x: 490, y: 420))
    glassBottom.line(to: NSPoint(x: 534, y: 500))
    glassBottom.curve(to: NSPoint(x: 684, y: 260), controlPoint1: NSPoint(x: 534, y: 420), controlPoint2: NSPoint(x: 684, y: 400))
    glassBottom.close()

    // Tout le sablier dans un calque avec une ombre douce.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -16), blur: 36, color: NSColor.black.withAlphaComponent(0.30).cgColor)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)

    // Verre teinté
    NSColor.white.withAlphaComponent(0.22).setFill()
    glassTop.fill()
    glassBottom.fill()

    // Sable restant en haut
    ctx.saveGState()
    glassTop.addClip()
    NSGradient(starting: gold, ending: goldDark)!.draw(in: NSRect(x: 300, y: 520, width: 420, height: 120), angle: -90)
    ctx.restoreGState()

    // Tas de sable en bas
    ctx.saveGState()
    glassBottom.addClip()
    let pile = NSBezierPath()
    pile.move(to: NSPoint(x: 330, y: 250))
    pile.curve(to: NSPoint(x: 512, y: 400), controlPoint1: NSPoint(x: 400, y: 300), controlPoint2: NSPoint(x: 470, y: 400))
    pile.curve(to: NSPoint(x: 694, y: 250), controlPoint1: NSPoint(x: 554, y: 400), controlPoint2: NSPoint(x: 624, y: 300))
    pile.close()
    NSGradient(starting: gold, ending: goldDark)!.draw(in: pile, angle: -90)
    ctx.restoreGState()

    // Filet de sable qui s'écoule
    let streamPath = NSBezierPath()
    streamPath.move(to: NSPoint(x: 512, y: 520))
    streamPath.line(to: NSPoint(x: 512, y: 400))
    stroke(streamPath, gold, 12)

    // Contour du verre
    stroke(glassTop, NSColor.white.withAlphaComponent(0.9), 16)
    stroke(glassBottom, NSColor.white.withAlphaComponent(0.9), 16)

    // Socles
    cream.setFill()
    NSBezierPath(roundedRect: NSRect(x: 290, y: 750, width: 444, height: 64), xRadius: 32, yRadius: 32).fill()
    NSBezierPath(roundedRect: NSRect(x: 290, y: 210, width: 444, height: 64), xRadius: 32, yRadius: 32).fill()

    ctx.endTransparencyLayer()
    ctx.restoreGState()
}

func renderPNG(size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    let ctx = context.cgContext
    ctx.scaleBy(x: CGFloat(size) / canvas, y: CGFloat(size) / canvas)
    drawIcon(in: ctx)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let iconset = root.appendingPathComponent("Resources/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for base in [16, 32, 128, 256, 512] {
    try renderPNG(size: base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try renderPNG(size: base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try renderPNG(size: 1024).write(to: root.appendingPathComponent("Resources/AppIcon-1024.png"))
print("Iconset écrit dans \(iconset.path)")
