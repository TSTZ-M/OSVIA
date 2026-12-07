// 把模拟器原始截图拼成带标题的商店截图：尺寸与原图相同、无透明通道
// 用法: swift tools/store_shots.swift <原图目录> <输出目录>
import AppKit
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count == 3 else { fatalError("用法: store_shots.swift <原图目录> <输出目录>") }
let rawDir = URL(fileURLWithPath: args[1]), outDir = URL(fileURLWithPath: args[2])
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let cards: [(file: String, title: String, sub: String)] = [
    ("1-plan", "一句话，理清安排", "对话、日程、提醒，一个助手接住"),
    ("2-calc", "算得清楚，看得明白", "精确计算，表格一目了然"),
    ("3-write", "改写、翻译、起草", "直接给到能发出去的版本"),
    ("4-tools", "常用工具，装进一个 App", "识别文字 · 扫描 · PDF · 图片 · 音视频"),
    ("5-drawer", "聊过的，随时找回", "全文搜索 · 置顶 · 按时间归类"),
]

func color(_ hex: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}

func draw(_ text: String, size: CGFloat, weight: NSFont.Weight, color c: NSColor, top: CGFloat, width W: CGFloat, height H: CGFloat) {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    var font = NSFont.systemFont(ofSize: size, weight: weight)
    let attrs = { (f: NSFont) -> [NSAttributedString.Key: Any] in [.font: f, .foregroundColor: c, .paragraphStyle: style] }
    // 太长就缩小到一行放得下
    let natural = (text as NSString).size(withAttributes: attrs(font)).width
    if natural > W * 0.9 { font = NSFont.systemFont(ofSize: size * W * 0.9 / natural, weight: weight) }
    let h = size * 1.5
    (text as NSString).draw(in: CGRect(x: 0, y: H - top - h, width: W, height: h), withAttributes: attrs(font))
}

var made = 0
for device in ["6.9", "6.3", "13"] {   // 13 = iPad 13 英寸
    for card in cards {
        let src = rawDir.appendingPathComponent("\(device)-\(card.file).png")
        guard let source = CGImageSourceCreateWithURL(src as CFURL, nil), let shot = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            fatalError("读不到 \(src.path)")
        }
        let W = CGFloat(shot.width), H = CGFloat(shot.height)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: shot.width, height: shot.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.interpolationQuality = .high
        let bg = CGGradient(colorsSpace: space, colors: [color(0x0B0F14).cgColor, color(0x10261F).cgColor] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: H), end: CGPoint(x: 0, y: 0), options: [])

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        draw(card.title, size: W * 0.076, weight: .bold, color: .white, top: H * 0.045, width: W, height: H)
        draw(card.sub, size: W * 0.037, weight: .regular, color: color(0x8FD9BC), top: H * 0.102, width: W, height: H)
        NSGraphicsContext.restoreGraphicsState()

        let top = H * 0.165
        let h = H - top - H * 0.03
        let w = h * W / H
        let rect = CGRect(x: (W - w) / 2, y: H - top - h, width: w, height: h)
        let radius = device == "13" ? w * 0.045 : w * 0.13   // iPad 屏幕圆角小得多
        let bezel = w * 0.022
        let outer = rect.insetBy(dx: -bezel, dy: -bezel)
        let outerPath = CGPath(roundedRect: outer, cornerWidth: radius + bezel, cornerHeight: radius + bezel, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -W * 0.02), blur: W * 0.06, color: color(0x000000, 0.55).cgColor)
        ctx.addPath(outerPath)
        ctx.setFillColor(color(0x000000).cgColor)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(outerPath)
        ctx.setStrokeColor(color(0xFFFFFF, 0.22).cgColor)
        ctx.setLineWidth(W * 0.003)
        ctx.strokePath()
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.clip()
        ctx.draw(shot, in: rect)
        ctx.restoreGState()

        let dest = outDir.appendingPathComponent("\(device)-\(card.file).png")
        let writer = CGImageDestinationCreateWithURL(dest as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(writer, ctx.makeImage()!, nil)
        guard CGImageDestinationFinalize(writer) else { fatalError("写不出 \(dest.path)") }
        made += 1
    }
}
print("STORE_SHOTS \(made)")
