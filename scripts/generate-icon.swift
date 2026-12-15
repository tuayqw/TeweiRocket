// 在 macOS 上生成 AppIcon1024.png（仓库里不存二进制图标，CI 构建前生成）。
// 用法：swift scripts/generate-icon.swift [输出路径]
import AppKit
import Foundation

let outputPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "TeweiRocket/Assets.xcassets/AppIcon.appiconset/AppIcon1024.png"
let size = 1024
guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
) else { fatalError("无法创建位图") }

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let rect = NSRect(x: 0, y: 0, width: size, height: size)

// 背景：蓝紫渐变
let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.13, green: 0.45, blue: 0.95, alpha: 1),
    NSColor(calibratedRed: 0.45, green: 0.30, blue: 0.95, alpha: 1),
])!
gradient.draw(in: rect, angle: -45)

// 火箭主体（白色，朝右上）
let body = NSBezierPath()
body.move(to: NSPoint(x: 720, y: 760))            // 机头
body.curve(to: NSPoint(x: 560, y: 430),
           controlPoint1: NSPoint(x: 640, y: 640),
           controlPoint2: NSPoint(x: 590, y: 540))
body.line(to: NSPoint(x: 430, y: 560))
body.curve(to: NSPoint(x: 720, y: 760),
           controlPoint1: NSPoint(x: 540, y: 640),
           controlPoint2: NSPoint(x: 640, y: 700))
body.close()
NSColor.white.setFill()
body.fill()

// 尾翼
let fin = NSBezierPath()
fin.move(to: NSPoint(x: 470, y: 600))
fin.line(to: NSPoint(x: 330, y: 470))
fin.line(to: NSPoint(x: 430, y: 430))
fin.line(to: NSPoint(x: 560, y: 540))
fin.close()
NSColor(calibratedRed: 1, green: 0.62, blue: 0.25, alpha: 1).setFill()
fin.fill()

// 舷窗
let window = NSBezierPath(ovalIn: NSRect(x: 585, y: 585, width: 95, height: 95))
NSColor(calibratedRed: 0.13, green: 0.45, blue: 0.95, alpha: 1).setFill()
window.fill()

// 尾焰
let flame = NSBezierPath()
flame.move(to: NSPoint(x: 400, y: 500))
flame.line(to: NSPoint(x: 265, y: 265))
flame.line(to: NSPoint(x: 500, y: 400))
flame.close()
NSColor(calibratedRed: 1, green: 0.45, blue: 0.30, alpha: 1).setFill()
flame.fill()

NSGraphicsContext.restoreGraphicsState()

guard let data = rep.representation(using: .png, properties: [:]) else {
    fatalError("PNG 编码失败")
}
let url = URL(fileURLWithPath: outputPath)
try FileManager.default.createDirectory(
    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
try data.write(to: url)
print("已生成 \(outputPath)（\(data.count) 字节）")
