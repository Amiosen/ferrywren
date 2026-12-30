// Draws the app icon and writes macos/AppIcon.icns.  Run: swift scripts/make-icon.swift
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

/// Draws on a 1024-point canvas, origin at the bottom left.
func draw(_ g: CGContext) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    func fill(_ path: CGPath, _ colors: [CGColor], from: CGPoint, to: CGPoint) {
        g.saveGState()
        g.addPath(path)
        g.clip()
        g.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!,
                             start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        g.restoreGState()
    }

    // Tile, following the macOS icon grid.
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                      cornerWidth: 185, cornerHeight: 185, transform: nil)
    g.saveGState()
    g.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
    g.addPath(tile)
    g.setFillColor(color(0x0E1422))
    g.fillPath()
    g.restoreGState()
    fill(tile, [color(0x1D2B45), color(0x0A0D14)], from: p(300, 924), to: p(700, 100))

    let mint = color(0x4BF0BC), sky = color(0x3BA7FF)

    // A wren: round body, cocked tail, short fine beak.
    let bird = CGMutablePath()
    bird.move(to: p(792, 614))                                             // beak tip
    bird.addLine(to: p(694, 642))
    bird.addCurve(to: p(566, 708), control1: p(670, 692), control2: p(620, 716)) // crown
    bird.addCurve(to: p(452, 590), control1: p(498, 698), control2: p(478, 632)) // nape
    bird.addCurve(to: p(362, 570), control1: p(428, 566), control2: p(396, 562)) // back
    bird.addCurve(to: p(252, 752), control1: p(322, 620), control2: p(292, 690)) // tail, up
    bird.addCurve(to: p(206, 728), control1: p(238, 772), control2: p(204, 758))
    bird.addCurve(to: p(270, 508), control1: p(210, 640), control2: p(234, 564)) // tail, down
    bird.addCurve(to: p(476, 342), control1: p(298, 414), control2: p(376, 342)) // belly
    bird.addCurve(to: p(694, 564), control1: p(606, 342), control2: p(692, 444)) // breast
    bird.addCurve(to: p(702, 592), control1: p(696, 576), control2: p(698, 586))
    bird.closeSubpath()
    fill(bird, [mint, sky], from: p(300, 760), to: p(660, 340))

    let wing = CGMutablePath()
    wing.move(to: p(360, 516))
    wing.addCurve(to: p(586, 526), control1: p(420, 580), control2: p(530, 584))
    wing.addCurve(to: p(360, 516), control1: p(540, 418), control2: p(420, 420))
    g.addPath(wing)
    g.setFillColor(color(0x0A0D14, 0.28))
    g.fillPath()

    g.setFillColor(color(0x0A0D14))
    g.fillEllipse(in: CGRect(x: 612, y: 622, width: 34, height: 34))

    // The water it crosses.
    g.setLineCap(.round)
    g.setLineWidth(30)
    for (y, inset, alpha) in [(268.0, 0.0, 0.85), (206.0, 90.0, 0.4)] {
        let wave = CGMutablePath()
        var x = 252 + inset
        wave.move(to: p(x, y))
        while x + 130 <= 772 - inset + 1 {
            wave.addCurve(to: p(x + 130, y), control1: p(x + 40, y + 34), control2: p(x + 90, y - 34))
            x += 130
        }
        g.addPath(wave)
        g.setStrokeColor(color(0x3BA7FF, alpha))
        g.strokePath()
    }
}

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let g = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        draw(g)
        let png = NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!
        try! png.write(to: set.appendingPathComponent("icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
    }
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", set.path, "-o", root.appendingPathComponent("macos/AppIcon.icns").path]
try! iconutil.run()
iconutil.waitUntilExit()
if CommandLine.arguments.count > 1 {
    try? FileManager.default.removeItem(atPath: CommandLine.arguments[1])
    try! FileManager.default.copyItem(at: set.appendingPathComponent("icon_512x512.png"), to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
exit(iconutil.terminationStatus)
