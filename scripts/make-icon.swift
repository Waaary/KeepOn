// 把一张方图做成 macOS 图标：内容缩到 824/1024、圆角 squircle、其余透明。
// 用法: swift make-icon.swift <输入.png> <输出.png>
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 3 else {
    print("用法: swift make-icon.swift <输入.png> <输出.png>")
    exit(1)
}
let inputURL = URL(fileURLWithPath: args[1])
let outputURL = URL(fileURLWithPath: args[2])

guard let source = CGImageSourceCreateWithURL(inputURL as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    print("读不到输入图")
    exit(1)
}

let canvas: CGFloat = 1024
let inset: CGFloat = 100
let content = canvas - inset * 2
let radius: CGFloat = 185

let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil, width: Int(canvas), height: Int(canvas),
    bitsPerComponent: 8, bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    print("建不了画布")
    exit(1)
}

ctx.clear(CGRect(x: 0, y: 0, width: canvas, height: canvas))
let rect = CGRect(x: inset, y: inset, width: content, height: content)
let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
ctx.addPath(path)
ctx.clip()
ctx.interpolationQuality = .high
ctx.draw(image, in: rect)

guard let out = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(outputURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    print("写不了输出")
    exit(1)
}
CGImageDestinationAddImage(dest, out, nil)
CGImageDestinationFinalize(dest)
print("已生成 \(outputURL.path)")
