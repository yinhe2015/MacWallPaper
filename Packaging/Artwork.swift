import AppKit

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
func canvas(_ width: Int, _ height: Int, _ scale: CGFloat, _ name: String, draw: () -> Void) throws {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(CGFloat(width)*scale),
        pixelsHigh: Int(CGFloat(height)*scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = NSSize(width: width, height: height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)!
    draw()
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: name))
}
func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ paint: NSColor) {
    paint.setFill()
    NSBezierPath(ovalIn: NSRect(x: x-r,y: y-r,width: 2*r,height: 2*r)).fill()
}
func ridge(_ h: CGFloat, _ amplitude: CGFloat, _ a: Int, _ b: Int) {
    let path = NSBezierPath()
    path.move(to: .zero)
    path.line(to: NSPoint(x: 0,y: h))
    path.curve(to: NSPoint(x: 1024,y: h+30), controlPoint1: NSPoint(x: 420,y: h + amplitude),
               controlPoint2: NSPoint(x: 640,y: h - amplitude))
    path.line(to: NSPoint(x: 1024,y: 0))
    path.close()
    NSGradient(starting: color(a), ending: color(b))!.draw(in: path, angle: -28)
}
func mark() {
    let shape = NSBezierPath(roundedRect: NSRect(x: 90, y: 90, width: 844, height: 844), xRadius: 188, yRadius: 188)
    shape.addClip()
    NSGradient(colors: [color(0x26307B), color(0x7955E7), color(0xF69BBB), color(0xFFDBA1)])!.draw(in: shape, angle: -80)
    disc(632, 531, 148, color(0xFFF2CB))
    for (x,y,r) in [(310,680,12),(450,778,8),(795,730,7),(248,562,6),(510,625,5)] {
        disc(CGFloat(x),CGFloat(y),CGFloat(r),.white)
    }
    ridge(455, 345, 0x9894FF, 0x6650DE)
    ridge(417, -405, 0x7454EC, 0x33329A)
    ridge(266, 435, 0x322CA1, 0x181852)
}
func text(_ string: String, _ y: CGFloat, _ font: NSFont, _ ink: NSColor) {
    let attr: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
    let width = string.size(withAttributes: attr).width
    string.draw(at: NSPoint(x: (680-width)/2, y: y), withAttributes: attr)
}
func background() {
    let rect = NSRect(x: 0, y: 0, width: 680, height: 430)
    NSGradient(starting: color(0xFAFAFF), ending: color(0xE0DFFF))!.draw(in: rect, angle: -80)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current!.cgContext.scaleBy(x: 0.68, y: 0.28)
    ridge(163, 266, 0xE0DBFD, 0xBDBAF8)
    ridge(114, -206, 0xCAC2FA, 0xABAAF0)
    NSGraphicsContext.restoreGraphicsState()
    text("MacWallPaper", 345, .systemFont(ofSize: 31, weight: .bold), color(0x24204F))
    text("将左侧应用拖到右侧的「应用程序」文件夹", 308, .systemFont(ofSize: 16, weight: .medium), color(0x514E76))
    for x in [174,506] {
        let path = NSBezierPath(roundedRect: NSRect(x: x-97, y: 84, width: 194, height: 190), xRadius: 28, yRadius: 28)
        NSColor.white.withAlphaComponent(0.7).setFill()
        path.fill()
        color(0xC6C4F0).setStroke()
        path.lineWidth = 1.6
        path.stroke()
    }
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 311,y: 183))
    arrow.line(to: NSPoint(x: 369,y: 183))
    arrow.move(to: NSPoint(x: 350,y: 202))
    arrow.line(to: NSPoint(x: 369,y: 183))
    arrow.line(to: NSPoint(x: 350,y: 164))
    arrow.lineWidth = 6
    arrow.lineJoinStyle = .round
    arrow.lineCapStyle = .round
    color(0x6A5BDD).setStroke()
    arrow.stroke()
}
let output = CommandLine.arguments[1]
for size in [16, 32, 128, 256, 512] {
    for scale in [1,2] {
        let file = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try canvas(1024, 1024, CGFloat(size * scale)/1024, output + "/MacWallPaper.iconset/" + file, draw: mark)
    }
}
if CommandLine.arguments.last == "1" { for scale in [1,2] { try canvas(680,430,CGFloat(scale),output+"/background\(scale).png",draw: background) } }
