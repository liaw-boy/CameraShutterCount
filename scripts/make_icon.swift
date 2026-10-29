import AppKit
import CoreGraphics

// Usage: swift make_icon.swift <output.png>
// Flat light tile with the Lucide "aperture" glyph (ISC) in the app accent colour,
// matching the in-app shutter-detection tab icon.
let size: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8,
                          bytesPerRow: 0, space: cs,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [r / 255, g / 255, b / 255, a])!
}
func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: stops.map { $0.1 } as CFArray, locations: stops.map { $0.0 })!
}

// Full-bleed opaque background; the system applies the icon mask.
ctx.drawLinearGradient(gradient([(0, rgb(255, 255, 255)), (1, rgb(232, 235, 242))]),
                       start: CGPoint(x: size / 2, y: size), end: CGPoint(x: size / 2, y: 0), options: [])

// Lucide aperture, 24-unit grid, y axis flipped for CoreGraphics.
let unit: CGFloat = 29
let origin = CGPoint(x: (size - 24 * unit) / 2, y: (size + 24 * unit) / 2)
func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: origin.x + x * unit, y: origin.y - y * unit) }

let glyph = CGMutablePath()
glyph.addEllipse(in: CGRect(x: pt(2, 12).x, y: pt(12, 22).y, width: 20 * unit, height: 20 * unit))
let segments: [((CGFloat, CGFloat), (CGFloat, CGFloat))] = [
    ((14.31, 8), (20.05, 17.94)), ((9.69, 8), (21.17, 8)), ((7.38, 12), (13.12, 2.06)),
    ((9.69, 16), (3.95, 6.06)), ((14.31, 16), (2.83, 16)), ((16.62, 12), (10.88, 21.94))
]
for (a, b) in segments {
    glyph.move(to: pt(a.0, a.1)); glyph.addLine(to: pt(b.0, b.1))
}

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 22, color: rgb(150, 30, 15, 0.28))
ctx.setLineWidth(2 * unit * 0.9); ctx.setLineCap(.round); ctx.setLineJoin(.round)
ctx.setStrokeColor(rgb(229, 67, 44))
ctx.addPath(glyph); ctx.strokePath()
ctx.restoreGState()

guard let image = ctx.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: image)
let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png")
try rep.representation(using: .png, properties: [:])!.write(to: out)
