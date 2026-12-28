// Draws the app icon. Usage: swift scripts/make_icon.swift App/Resources/Assets.xcassets/AppIcon.appiconset
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ v: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: srgb, components: [CGFloat(v >> 16 & 255) / 255, CGFloat(v >> 8 & 255) / 255, CGFloat(v & 255) / 255, a])!
}

func draw(_ px: Int) -> Data {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    let plate = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
    c.addPath(plate); c.setFillColor(rgb(0x070D1A)); c.fillPath()
    c.saveGState()
    c.addPath(plate); c.clip()
    // Range rings centred on the viewer, low in the frame, as if looking up.
    let eye = CGPoint(x: 512, y: 236)
    for (r, a) in [(150.0, 0.95), (320, 0.7), (490, 0.48), (660, 0.3)] {
        c.setStrokeColor(rgb(0x4A6FA8, a)); c.setLineWidth(px < 64 ? 14 : 5)
        c.strokeEllipse(in: CGRect(x: eye.x - r, y: eye.y - r, width: 2 * r, height: 2 * r))
    }
    c.setFillColor(rgb(0xEDF2FA)); c.fillEllipse(in: CGRect(x: eye.x - 20, y: eye.y - 20, width: 40, height: 40))
    // Contrail, then the aircraft climbing to the upper right.
    let angle = CGFloat.pi / 4, plane = CGPoint(x: 560, y: 590)
    for (i, side) in [-1.0, 1.0].enumerated() {
        _ = i
        let off = CGPoint(x: cos(angle + .pi / 2) * 34 * CGFloat(side), y: sin(angle + .pi / 2) * 34 * CGFloat(side))
        for k in 0..<40 {
            let a = 130 + CGFloat(k) * 14, b = a + 14.5
            c.setStrokeColor(rgb(0xFFB52E, 0.75 * (1 - Double(k) / 40))); c.setLineWidth(11)
            c.move(to: CGPoint(x: plane.x + off.x - cos(angle) * a, y: plane.y + off.y - sin(angle) * a))
            c.addLine(to: CGPoint(x: plane.x + off.x - cos(angle) * b, y: plane.y + off.y - sin(angle) * b))
            c.strokePath()
        }
    }
    let half: [(CGFloat, CGFloat)] = [(0, -1), (0.055, -0.93), (0.095, -0.80), (0.105, -0.30), (0.30, -0.12), (0.30, -0.22), (0.39, -0.22), (0.39, -0.04),
        (0.96, 0.34), (0.96, 0.45), (0.105, 0.20), (0.075, 0.66), (0.36, 0.87), (0.36, 0.97), (0, 0.88)]
    let p = CGMutablePath()
    p.addLines(between: (half + half.reversed().map { (-$0.0, $0.1) }).map { CGPoint(x: $0.0, y: -$0.1) })
    p.closeSubpath()
    c.translateBy(x: plane.x, y: plane.y); c.rotate(by: angle - .pi / 2); c.scaleBy(x: 235, y: 235)
    c.addPath(p); c.setFillColor(rgb(0xFFB52E)); c.fillPath()
    c.restoreGState()
    c.addPath(plate); c.setStrokeColor(rgb(0x2B3E60)); c.setLineWidth(4); c.strokePath()
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for pt in [16, 32, 128, 256, 512] {
    for s in [1, 2] {
        let name = "icon_\(pt)@\(s)x.png"
        try! draw(pt * s).write(to: out.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(pt)x\(pt)", "scale": "\(s)x", "filename": name])
    }
}
let json: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try! JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]).write(to: out.appendingPathComponent("Contents.json"))
