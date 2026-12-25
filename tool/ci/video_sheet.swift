// CI：把录屏按时间取帧拼成一张图。用法：swift video_sheet.swift in.mp4 out.png 起始秒 间隔秒 帧数
import AVFoundation
import AppKit
let a = CommandLine.arguments
let start = Double(a[3])!, step = Double(a[4])!, count = Int(a[5])!
let gen = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: a[1])))
gen.requestedTimeToleranceBefore = .zero
gen.requestedTimeToleranceAfter = .zero
let w = 200, h = 434, cols = 10, rows = (count + cols - 1) / cols
let ctx = CGContext(data: nil, width: cols * (w + 6), height: rows * (h + 6), bitsPerComponent: 8, bytesPerRow: 0,
  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
for i in 0..<count {
  let t = CMTime(seconds: start + Double(i) * step, preferredTimescale: 600)
  guard let img = try? gen.copyCGImage(at: t, actualTime: nil) else { continue }
  ctx.draw(img, in: CGRect(x: (i % cols) * (w + 6), y: ctx.height - (i / cols + 1) * (h + 6), width: w, height: h))
}
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
