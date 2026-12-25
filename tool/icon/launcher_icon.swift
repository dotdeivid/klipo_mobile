// Builds the adaptive launcher icon layers from icon_yacare.png.
//
//   swift tool/icon/launcher_icon.swift      (run from mobile/)
//
// The source has a black background. Black connected to the image border
// becomes transparent; black inside the drawing (clapper stripes, pupil)
// stays. The drawing is cropped, centered in the 66dp safe zone of the
// 108dp adaptive canvas and written per density, plus a white monochrome
// layer where the dark parts are holes.
import AppKit

let source = "tool/icon/icon_yacare.png"
let res = "android/app/src/main/res"
let densities: [(String, Int)] = [("mdpi", 108), ("hdpi", 162), ("xhdpi", 216), ("xxhdpi", 324), ("xxxhdpi", 432)]
let contentWidthDp = 58.0   // of 108: the wide drawing stays inside the safe circle
let darkThreshold = 70      // brightest channel below this counts as background

guard let image = NSImage(contentsOfFile: source),
      let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
  fatalError("Cannot read \(source)")
}
let w = cg.width, h = cg.height
var px = [UInt8](repeating: 0, count: w * h * 4)
let space = CGColorSpaceCreateDeviceRGB()
let info = CGImageAlphaInfo.premultipliedLast.rawValue
let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: info)!
ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

func brightness(_ i: Int) -> Int { Int(max(px[i * 4], px[i * 4 + 1], px[i * 4 + 2])) }

// Flood fill the background from the border.
var background = [Bool](repeating: false, count: w * h)
var stack: [Int] = []
for x in 0..<w { stack.append(x); stack.append((h - 1) * w + x) }
for y in 0..<h { stack.append(y * w); stack.append(y * w + w - 1) }
while let i = stack.popLast() {
  if background[i] || brightness(i) >= darkThreshold { continue }
  background[i] = true
  let x = i % w, y = i / w
  if x > 0 { stack.append(i - 1) }
  if x < w - 1 { stack.append(i + 1) }
  if y > 0 { stack.append(i - w) }
  if y < h - 1 { stack.append(i + w) }
}

// Foreground: background transparent, with a soft edge from the dark fringe.
var fg = px
var mono = [UInt8](repeating: 0, count: w * h * 4)
var minX = w, minY = h, maxX = 0, maxY = 0
for i in 0..<(w * h) {
  let b = brightness(i)
  var alpha = 255
  if background[i] {
    alpha = 0
  } else {
    let x = i % w, y = i / w
    let nearBackground = (x > 0 && background[i - 1]) || (x < w - 1 && background[i + 1])
      || (y > 0 && background[i - w]) || (y < h - 1 && background[i + w])
    if nearBackground { alpha = min(255, b * 2) }
    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
  }
  for c in 0..<3 { fg[i * 4 + c] = UInt8(Int(px[i * 4 + c]) * alpha / 255) }
  fg[i * 4 + 3] = UInt8(alpha)
  // Monochrome: white where the drawing is bright; dark parts are holes.
  let m = background[i] ? 0 : min(255, max(0, (b - 40) * 2))
  for c in 0..<3 { mono[i * 4 + c] = UInt8(m) }
  mono[i * 4 + 3] = UInt8(m)
}

func cgImage(_ data: inout [UInt8]) -> CGImage {
  let c = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: info)!
  return c.makeImage()!
}
let crop = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
let layers = [("ic_launcher_foreground", cgImage(&fg).cropping(to: crop)!),
              ("ic_launcher_monochrome", cgImage(&mono).cropping(to: crop)!)]

for (density, side) in densities {
  let dir = "\(res)/mipmap-\(density)"
  try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
  for (name, layer) in layers {
    let out = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)!
    out.interpolationQuality = .high
    let scale = Double(side) * contentWidthDp / 108 / Double(layer.width)
    let dw = Double(layer.width) * scale, dh = Double(layer.height) * scale
    out.draw(layer, in: CGRect(x: (Double(side) - dw) / 2, y: (Double(side) - dh) / 2, width: dw, height: dh))
    let rep = NSBitmapImageRep(cgImage: out.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
  }
}
print("crop \(crop), wrote \(densities.count * 2) files")
