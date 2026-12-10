// Page rendering: on-screen bitmaps (optionally in dark mode), plus the picker's previews.

import Cocoa
import CoreImage
import PDFKit

func pageSize(_ page: PDFPage) -> NSSize {
  let b = page.bounds(for: .cropBox)
  return (page.rotation % 180 == 0) ? b.size : NSSize(width: b.height, height: b.width)
}

// Filters work on gamma-encoded sRGB values (not linear light), so the numbers below are the
// colours you actually see: white paper becomes 0.11 grey, black text 0.84 + 0.11.
private let ciContext = CIContext(options: [
  .cacheIntermediates: false,
  .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
])

/// Dark mode for a rendered page: lightness is inverted but hues are kept (blue links stay blue),
/// and pure black/white are softened to a dark grey page with light grey text.
func darkened(_ img: CGImage) -> CGImage {
  let ci = CIImage(cgImage: img)
  guard let inv = CIFilter(name: "CIColorInvert", parameters: [kCIInputImageKey: ci])?.outputImage,
        let hue = CIFilter(name: "CIHueAdjust", parameters: [kCIInputImageKey: inv, kCIInputAngleKey: Double.pi])?.outputImage,
        let soft = CIFilter(name: "CIColorMatrix", parameters: [
          kCIInputImageKey: hue,
          "inputRVector": CIVector(x: 0.84, y: 0, z: 0, w: 0),
          "inputGVector": CIVector(x: 0, y: 0.84, z: 0, w: 0),
          "inputBVector": CIVector(x: 0, y: 0, z: 0.84, w: 0),
          "inputBiasVector": CIVector(x: 0.11, y: 0.11, z: 0.12, w: 0),
        ])?.outputImage,
        let out = ciContext.createCGImage(soft, from: ci.extent, format: .RGBA8,
                                          colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
  else { return img }
  return out
}

/// The page background colour in dark mode (what white paper becomes).
let darkPaper = CGColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)

func renderPage(_ page: PDFPage, size: NSSize, scale: CGFloat, dark: Bool = false) -> CGImage? {
  let w = Int((size.width * scale).rounded(.up)), h = Int((size.height * scale).rounded(.up))
  guard w > 0, h > 0, w * h < 80_000_000,
        let cs = CGColorSpace(name: CGColorSpace.sRGB),
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
  ctx.setFillColor(CGColor(gray: 1, alpha: 1))
  ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
  ctx.interpolationQuality = .high
  ctx.scaleBy(x: scale, y: scale)
  page.draw(with: .cropBox, to: ctx)
  guard let img = ctx.makeImage() else { return nil }
  return dark ? darkened(img) : img
}

// MARK: - Previews for the Neovim template picker

/// Draws PDF pages as truecolour Unicode quadrant blocks (2×2 sub-pixels per character cell).
/// `cellAspect` is the height of a terminal cell divided by its width.
func ansiPreview(_ doc: PDFDocument, pages: [Int], cols: Int, rows: Int, cellAspect: Double) -> String {
  let ps = pages.compactMap { doc.page(at: $0 - 1) }
  guard !ps.isEmpty, cols > 4, rows > 2 else { return "" }
  let gap = 1 // blank cells between pages
  let sizes = ps.map(pageSize)
  // Lay the pages out in a column or a row, whichever shows them bigger.
  func fit(_ vertical: Bool) -> Double {
    let n = Double(ps.count)
    if vertical {
      let maxW = sizes.map { Double($0.width) }.max()!, sumH = sizes.map { Double($0.height) }.reduce(0, +)
      return min(Double(cols) / maxW, (Double(rows) - Double(gap) * (n - 1)) * cellAspect / sumH)
    }
    let sumW = sizes.map { Double($0.width) }.reduce(0, +), maxH = sizes.map { Double($0.height) }.max()!
    return min((Double(cols) - Double(gap * 2) * (n - 1)) / sumW, Double(rows) * cellAspect / maxH)
  }
  let vertical = fit(true) >= fit(false)
  let s = max(fit(vertical), 0.0001) // character cells (widths) per PDF point
  var blocks: [(x: Int, y: Int, w: Int, h: Int, page: PDFPage)] = []
  var cx = 0, cy = 0
  for (i, p) in ps.enumerated() {
    let w = max(1, Int((Double(sizes[i].width) * s).rounded(.down)))
    let h = max(1, Int((Double(sizes[i].height) * s / cellAspect).rounded(.down)))
    blocks.append((cx, cy, w, h, p))
    if vertical { cy += h + gap } else { cx += w + gap * 2 }
  }
  let usedW = blocks.map { $0.x + $0.w }.max()!, usedH = blocks.map { $0.y + $0.h }.max()!
  let left = max(0, (cols - usedW) / 2), top = max(0, (rows - usedH) / 2)
  // Sub-pixel canvas: 2×2 per cell. Negative = no page there (terminal background).
  let W = cols * 2, H = rows * 2, k = 6 // k: supersampling per sub-pixel
  var px = [SIMD3<Double>](repeating: SIMD3(-1, -1, -1), count: W * H)
  guard let cs = CGColorSpace(name: CGColorSpace.sRGB) else { return "" }
  for b in blocks {
    let bw = b.w * 2 * k, bh = b.h * 2 * k
    guard let ctx = CGContext(data: nil, width: bw, height: bh, bitsPerComponent: 8, bytesPerRow: bw * 4, space: cs,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { continue }
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: bw, height: bh))
    ctx.interpolationQuality = .high
    let sz = pageSize(b.page)
    ctx.scaleBy(x: CGFloat(bw) / sz.width, y: CGFloat(bh) / sz.height)
    b.page.draw(with: .cropBox, to: ctx)
    guard let data = ctx.data else { continue }
    let buf = data.bindMemory(to: UInt8.self, capacity: bw * bh * 4)
    withExtendedLifetime(ctx) {
      for y in 0..<(b.h * 2) {
        for x in 0..<(b.w * 2) {
          var acc = SIMD3<Double>(0, 0, 0)
          for yy in 0..<k {
            let row = (y * k + yy) * bw * 4 // bitmap memory starts at the top row
            for xx in 0..<k {
              let o = row + (x * k + xx) * 4
              acc += SIMD3(Double(buf[o]), Double(buf[o + 1]), Double(buf[o + 2]))
            }
          }
          let gx = (left + b.x) * 2 + x, gy = (top + b.y) * 2 + y
          if gx < W, gy < H { px[gy * W + gx] = acc / Double(k * k) }
        }
      }
    }
  }
  // Darken partly-inked sub-pixels so small text still reads as grey lines.
  px = px.map { c in
    if c.x < 0 { return c }
    let l = (c.x + c.y + c.z) / 3 / 255
    let f = l > 0.001 ? pow(l, 1.5) / l : 1
    return SIMD3(min(255, c.x * f), min(255, c.y * f), min(255, c.z * f))
  }
  let glyphs = [" ", "▘", "▝", "▀", "▖", "▌", "▞", "▛", "▗", "▚", "▐", "▜", "▄", "▙", "▟", "█"]
  func sgr(_ c: SIMD3<Double>, fg: Bool) -> String {
    "\u{1b}[\(fg ? 38 : 48);2;\(Int(c.x.rounded()));\(Int(c.y.rounded()));\(Int(c.z.rounded()))m"
  }
  var out = ""
  for r in 0..<rows {
    var line = "", fgCode = "", bgCode = "\u{1b}[49m", pending = 0 // pending: blank cells not yet written
    for c in 0..<cols {
      let q = [px[2 * r * W + 2 * c], px[2 * r * W + 2 * c + 1],
               px[(2 * r + 1) * W + 2 * c], px[(2 * r + 1) * W + 2 * c + 1]]
      if q.allSatisfy({ $0.x < 0 }) { pending += 1; continue }
      if pending > 0 {
        if bgCode != "\u{1b}[49m" { bgCode = "\u{1b}[49m"; line += bgCode }
        line += String(repeating: " ", count: pending); pending = 0
      }
      let qs = q.map { $0.x < 0 ? SIMD3<Double>(255, 255, 255) : $0 }
      // Best split of the four sub-pixels into two colours (glyph mask = sub-pixels in the fg colour).
      var best = (err: Double.infinity, mask: 0, fg: qs[0], bg: qs[0])
      for mask in 0..<8 { // masks 8...15 are the complements of these
        var f = SIMD3<Double>(0, 0, 0), g = SIMD3<Double>(0, 0, 0), nf = 0.0, ng = 0.0
        for i in 0..<4 { if mask & (1 << i) != 0 { f += qs[i]; nf += 1 } else { g += qs[i]; ng += 1 } }
        if nf > 0 { f /= nf }
        if ng > 0 { g /= ng }
        var e = 0.0
        for i in 0..<4 { let d = qs[i] - (mask & (1 << i) != 0 ? f : g); e += (d * d).sum() }
        if e < best.err - 1e-6 { best = (e, mask, f, g) }
      }
      let b = sgr(best.bg, fg: false)
      if b != bgCode { bgCode = b; line += b }
      if best.mask == 0 { line += " "; continue }
      let f = sgr(best.fg, fg: true)
      if f != fgCode { fgCode = f; line += f }
      line += glyphs[best.mask]
    }
    out += line + "\u{1b}[0m" + (r < rows - 1 ? "\r\n" : "")
  }
  return out
}

/// Renders pages (stacked or side by side, whichever is bigger) centred on a `w`×`h` canvas filled with `bg`.
func previewPNG(_ doc: PDFDocument, pages: [Int], w: Int, h: Int, bg: CGColor) -> Data? {
  let ps = pages.compactMap { doc.page(at: $0 - 1) }
  guard !ps.isEmpty, w > 8, h > 8, w * h < 40_000_000,
        let cs = CGColorSpace(name: CGColorSpace.sRGB),
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
  ctx.setFillColor(bg)
  ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
  let sizes = ps.map(pageSize), gap = Double(min(w, h)) * 0.03, n = Double(ps.count)
  let W = Double(w), H = Double(h)
  let sumW = sizes.map { Double($0.width) }.reduce(0, +), maxW = sizes.map { Double($0.width) }.max()!
  let sumH = sizes.map { Double($0.height) }.reduce(0, +), maxH = sizes.map { Double($0.height) }.max()!
  let sv = min(W / maxW, (H - gap * (n - 1)) / sumH), sh = min((W - gap * (n - 1)) / sumW, H / maxH)
  let vertical = sv >= sh, s = (vertical ? sv : sh) * 0.95 // leave a small margin
  let totalW = vertical ? maxW * s : sumW * s + gap * (n - 1)
  let totalH = vertical ? sumH * s + gap * (n - 1) : maxH * s
  var x = (W - totalW) / 2, yTop = (H - totalH) / 2
  ctx.interpolationQuality = .high
  for (i, p) in ps.enumerated() {
    let pw = Double(sizes[i].width) * s, ph = Double(sizes[i].height) * s
    let px = vertical ? (W - pw) / 2 : x
    let rect = CGRect(x: px, y: H - yTop - ph, width: pw, height: ph) // CG origin is bottom-left
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(rect)
    ctx.saveGState()
    ctx.clip(to: rect)
    ctx.translateBy(x: rect.minX, y: rect.minY)
    ctx.scaleBy(x: CGFloat(s), y: CGFloat(s))
    p.draw(with: .cropBox, to: ctx)
    ctx.restoreGState()
    if vertical { yTop += ph + gap } else { x += pw + gap }
  }
  guard let img = ctx.makeImage() else { return nil }
  return NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])
}
