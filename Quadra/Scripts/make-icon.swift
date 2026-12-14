// Builds Resources/AppIcon.icns from Resources/logo-source.png (a white mark on black):
// cuts the mark out by brightness and centres it on a dark macOS-style rounded tile.
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[1])
guard let src = NSImage(contentsOf: root.appendingPathComponent("Resources/logo-source.png")),
      let cg = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else { fatalError("can't read logo") }
let rep = NSBitmapImageRep(cgImage: cg)
let w = rep.pixelsWide, h = rep.pixelsHigh

func brightness(_ x: Int, _ y: Int) -> Double {
    guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return 0 }
    return (c.redComponent + c.greenComponent + c.blueComponent) / 3
}

// Bounding box of the bright pixels.
var minX = w, minY = h, maxX = 0, maxY = 0
for y in 0..<h { for x in 0..<w where brightness(x, y) > 0.5 {
    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
} }
let cx = Double(minX + maxX) / 2, cy = Double(minY + maxY) / 2
let side = Double(max(maxX - minX, maxY - minY)) * 1.04
let n = Int(side), x0 = Int(cx - side / 2), y0 = Int(cy - side / 2)

// Alpha-only mask of the mark. A CGContext's memory starts at the top row, same as the bitmap rep.
let mask: CGImage = {
    let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n,
                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    let data = ctx.data!.assumingMemoryBound(to: UInt8.self)
    for y in 0..<n { for x in 0..<n {
        let sx = x0 + x, sy = y0 + y
        let b = (sx >= 0 && sy >= 0 && sx < w && sy < h) ? brightness(sx, sy) : 0
        // Drop faint compression speckles in the black, keep edges smooth.
        data[y * n + x] = UInt8((min(1, max(0, (b - 0.08) / 0.84)) * 255).rounded())
    } }
    return ctx.makeImage()!
}()

let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: srgb, components: [CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255, a])!
}

func render(_ size: Int) -> Data {
    let s = CGFloat(size)
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    // macOS icon grid: 824/1024 tile, ~22.5% corner radius.
    let inset = s * 100 / 1024
    let tile = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let path = CGPath(roundedRect: tile, cornerWidth: tile.width * 0.225, cornerHeight: tile.width * 0.225, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.01), blur: s * 0.02, color: rgb(0x000000, 0.35))
    ctx.addPath(path); ctx.setFillColor(rgb(0x161616)); ctx.fillPath()
    ctx.restoreGState()
    // Deep black tile, lit slightly at the top.
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    let tileGrad = CGGradient(colorsSpace: srgb, colors: [rgb(0x262626), rgb(0x050505)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(tileGrad, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
    ctx.restoreGState()
    let logoSide = tile.width * 0.72
    let logoRect = CGRect(x: tile.midX - logoSide / 2, y: tile.midY - logoSide / 2, width: logoSide, height: logoSide)
    // Faint white glow behind the mark.
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    ctx.setShadow(offset: .zero, blur: s * 0.05, color: rgb(0xFFFFFF, 0.25))
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.clip(to: logoRect, mask: mask)
    ctx.setFillColor(rgb(0xFFFFFF)); ctx.fill(logoRect)
    ctx.endTransparencyLayer()
    ctx.restoreGState()
    // The mark: white at the top, a touch of grey at the bottom.
    ctx.saveGState()
    ctx.clip(to: logoRect, mask: mask)
    let logoGrad = CGGradient(colorsSpace: srgb, colors: [rgb(0xFFFFFF), rgb(0xD6D6D6)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(logoGrad, start: CGPoint(x: 0, y: logoRect.maxY), end: CGPoint(x: 0, y: logoRect.minY), options: [])
    ctx.restoreGState()
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

let iconset = root.appendingPathComponent(".build/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try! render(1024).write(to: root.appendingPathComponent("Resources/AppIcon-preview.png"))
print("logo bbox \(minX),\(minY)-\(maxX),\(maxY)")

// The bare mark, cropped tight, white on transparent: the toolbar draws it as a template image.
do {
    let bw = maxX - minX + 1, bh = maxY - minY + 1
    let ctx = CGContext(data: nil, width: bw, height: bh, bitsPerComponent: 8, bytesPerRow: 0,
                        space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // The mask is centred on the bbox, so offset it back by its padding.
    let pad = (Double(n) - Double(bw)) / 2, padY = (Double(n) - Double(bh)) / 2
    let r = CGRect(x: -pad, y: -padY, width: Double(n), height: Double(n))
    ctx.clip(to: r, mask: mask)
    ctx.setFillColor(rgb(0xFFFFFF)); ctx.fill(r)
    try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
        .write(to: root.appendingPathComponent("Resources/Logo.png"))
}
