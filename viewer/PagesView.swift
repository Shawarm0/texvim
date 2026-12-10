// The document view: all pages stacked (or in pairs), drawn from cached bitmaps, with text
// selection, search matches, highlights and the SyncTeX flash drawn on top.
// Coordinates: the view is flipped and one PDF point is one view point at magnification 1.

import Cocoa
import PDFKit

final class PagesView: NSView {
  private(set) var doc: PDFDocument?
  private(set) var frames: [NSRect] = []
  private var cache: [Int: (scale: CGFloat, image: CGImage)] = [:]
  var liveMagnify = false
  let margin: CGFloat = 18, gap: CGFloat = 14

  /// Show pages side by side in pairs (1–2, 3–4, ...).
  var twoUp = false
  /// Dark mode: pages drawn light-on-dark.
  var dark = false { didSet { if dark != oldValue { cache.removeAll(); needsDisplay = true } } }

  // SyncTeX flash
  var highlight: (page: Int, rect: NSRect)?
  var highlightAlpha: CGFloat = 0

  // Text selection (PDF page space rects per page index, computed when the selection changes)
  var selection: PDFSelection? {
    didSet {
      selectionRects = selection.map { rectsByPage($0) } ?? [:]
      needsDisplay = true
      onSelectionChange?()
    }
  }
  private(set) var selectionRects: [Int: [CGRect]] = [:]
  /// Where the current selection was started (page index, PDF page point): Shift-click extends from here.
  private var anchor: (page: Int, point: NSPoint)?

  // Search matches and the current one
  var matchRects: [Int: [CGRect]] = [:] { didSet { needsDisplay = true } }
  var currentMatch: (page: Int, rects: [CGRect])? { didSet { needsDisplay = true } }

  // Persistent highlights
  var highlights: [Highlight] = [] { didSet { needsDisplay = true } }

  var onDoubleClick: ((NSPoint) -> Void)?
  var onClick: ((NSPoint) -> Void)?
  var onKey: ((NSEvent) -> Bool)?
  var onSelectionChange: (() -> Void)?
  var onMenu: ((NSEvent, NSPoint) -> NSMenu?)?
  private var pendingClick: DispatchWorkItem?
  private var dragging = false
  private var downPoint = NSPoint.zero

  override var isFlipped: Bool { true }
  override var isOpaque: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  var renderScale: CGFloat {
    (enclosingScrollView?.magnification ?? 1) * (window?.backingScaleFactor ?? 2)
  }

  // MARK: layout

  private func layout(_ d: PDFDocument) -> ([NSRect], NSSize) {
    let sizes = (0..<d.pageCount).map { d.page(at: $0).map(pageSize) ?? .zero }
    var rects = [NSRect](repeating: .zero, count: sizes.count)
    // rows of one page, or of two side by side
    let per = twoUp ? 2 : 1
    let rows = stride(from: 0, to: sizes.count, by: per).map { Array($0..<min($0 + per, sizes.count)) }
    let rowWidth = { (r: [Int]) -> CGFloat in r.map { sizes[$0].width }.reduce(0, +) + CGFloat(r.count - 1) * self.gap }
    let maxW = rows.map(rowWidth).max() ?? 0
    var y = margin
    for r in rows {
      var x = margin + (maxW - rowWidth(r)) / 2
      let h = r.map { sizes[$0].height }.max() ?? 0
      for i in r {
        rects[i] = NSRect(x: x, y: y + (h - sizes[i].height) / 2, width: sizes[i].width, height: sizes[i].height)
        x += sizes[i].width + gap
      }
      y += h + gap
    }
    return (rects, NSSize(width: maxW + 2 * margin, height: max(y - gap + margin, 1)))
  }

  /// Swap in a new document. Pages intersecting `visible` are rendered *before* the swap, so the
  /// next frame shows the finished new pages: no blank or half-drawn frame in between.
  func replace(with newDoc: PDFDocument, visible: NSRect) {
    let (newFrames, size) = layout(newDoc)
    let scale = renderScale
    var newCache: [Int: (scale: CGFloat, image: CGImage)] = [:]
    let area = visible.insetBy(dx: 0, dy: -visible.height * 0.3)
    for (i, f) in newFrames.enumerated() where f.intersects(area) {
      if let page = newDoc.page(at: i), let img = renderPage(page, size: f.size, scale: scale, dark: dark) {
        newCache[i] = (scale, img)
      }
    }
    doc = newDoc
    frames = newFrames
    cache = newCache
    anchor = nil
    if selection != nil { selection = nil } // it belongs to the old document
    setFrameSize(size)
    window?.invalidateCursorRects(for: self)
    needsDisplay = true
  }

  /// Re-lay out the current document (e.g. after switching to two pages per row).
  func relayout() {
    guard let doc else { return }
    let (f, size) = layout(doc)
    frames = f
    cache.removeAll()
    setFrameSize(size)
    window?.invalidateCursorRects(for: self)
    needsDisplay = true
  }

  // MARK: coordinates

  func pageIndex(at p: NSPoint) -> Int? { frames.firstIndex { $0.contains(p) } }

  /// View point -> PDF page space (origin at the crop box's bottom-left, y up).
  func pagePoint(_ p: NSPoint, page i: Int) -> NSPoint {
    guard let page = doc?.page(at: i) else { return .zero }
    let f = frames[i], crop = page.bounds(for: .cropBox)
    return NSPoint(x: crop.minX + (p.x - f.minX), y: crop.minY + (f.maxY - p.y))
  }

  /// PDF page-space rect -> view rect.
  func viewRect(_ r: CGRect, page i: Int) -> NSRect {
    guard let page = doc?.page(at: i) else { return .zero }
    let f = frames[i], crop = page.bounds(for: .cropBox)
    return NSRect(x: f.minX + (r.minX - crop.minX), y: f.minY + (crop.maxY - r.maxY), width: r.width, height: r.height)
  }

  /// The page under `p`, or the nearest one, with the point clamped onto it (for drag-selection
  /// that runs into the gap between pages or past the last line).
  func nearestPagePoint(_ p: NSPoint) -> (page: Int, point: NSPoint)? {
    guard !frames.isEmpty else { return nil }
    let i = pageIndex(at: p) ?? frames.indices.min { a, b in dist(p, frames[a]) < dist(p, frames[b]) }!
    let f = frames[i]
    let c = NSPoint(x: min(max(p.x, f.minX + 0.5), f.maxX - 0.5), y: min(max(p.y, f.minY + 0.5), f.maxY - 0.5))
    return (i, pagePoint(c, page: i))
  }

  private func dist(_ p: NSPoint, _ r: NSRect) -> CGFloat {
    let dx = max(r.minX - p.x, 0, p.x - r.maxX), dy = max(r.minY - p.y, 0, p.y - r.maxY)
    return hypot(dx, dy)
  }

  func rectsByPage(_ sel: PDFSelection) -> [Int: [CGRect]] {
    guard let doc else { return [:] }
    var out: [Int: [CGRect]] = [:]
    for p in sel.pages {
      let i = doc.index(for: p)
      guard i >= 0 else { continue }
      out[i, default: []] += lineRects(sel, page: p)
    }
    return out
  }

  // MARK: drawing

  override func draw(_ dirtyRect: NSRect) {
    guard let ctx = NSGraphicsContext.current?.cgContext else { return }
    NSColor.underPageBackgroundColor.setFill()
    dirtyRect.fill()
    guard let doc else { return }
    let scale = renderScale
    for (i, f) in frames.enumerated() where f.insetBy(dx: -8, dy: -8).intersects(dirtyRect) {
      ctx.saveGState()
      ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 5, color: NSColor.black.withAlphaComponent(0.3).cgColor)
      ctx.setFillColor(dark ? darkPaper : CGColor(gray: 1, alpha: 1))
      ctx.fill(f)
      ctx.restoreGState()

      var entry = cache[i]
      if entry == nil || (abs(entry!.scale - scale) > 0.01 && !liveMagnify) {
        if let page = doc.page(at: i), let img = renderPage(page, size: f.size, scale: scale, dark: dark) {
          entry = (scale, img)
          cache[i] = entry
        }
      }
      if let img = entry?.image {
        ctx.saveGState()
        ctx.interpolationQuality = .high
        ctx.translateBy(x: f.minX, y: f.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: CGRect(origin: .zero, size: f.size))
        ctx.restoreGState()
      }
      drawOverlays(page: i, in: ctx)
    }
    evict()
  }

  /// Highlights, search matches, the selection and the SyncTeX flash for page `i`.
  private func drawOverlays(page i: Int, in ctx: CGContext) {
    // On paper, colours are multiplied so the text stays crisp and black; on the dark page they
    // are laid over translucently.
    func fill(_ rects: [CGRect], _ color: NSColor, radius: CGFloat = 1.5) {
      ctx.saveGState()
      ctx.setBlendMode(dark ? .normal : .multiply)
      color.setFill()
      for r in rects { NSBezierPath(roundedRect: viewRect(r, page: i), xRadius: radius, yRadius: radius).fill() }
      ctx.restoreGState()
    }
    for h in highlights where h.page == i {
      fill(h.rects, dark ? h.color.dark : h.color.paper)
      if !h.found { // text not found after a recompile: shown dashed at its old place
        NSColor.systemRed.withAlphaComponent(0.6).setStroke()
        for r in h.rects {
          let p = NSBezierPath(rect: viewRect(r, page: i))
          p.setLineDash([3, 2], count: 2, phase: 0)
          p.stroke()
        }
      }
    }
    if let m = matchRects[i] {
      fill(m, dark ? NSColor(srgbRed: 1, green: 0.85, blue: 0.2, alpha: 0.3) : NSColor(srgbRed: 1, green: 0.95, blue: 0.55, alpha: 1))
    }
    if let c = currentMatch, c.page == i {
      fill(c.rects, dark ? NSColor.systemOrange.withAlphaComponent(0.55) : NSColor(srgbRed: 1, green: 0.66, blue: 0.2, alpha: 1), radius: 2.5)
    }
    if let s = selectionRects[i] {
      let active = window?.firstResponder === self && window?.isKeyWindow == true
      // the page is always light paper: use the light-appearance selection colours, even when
      // macOS is in dark mode (the dark ones turn the text black when multiplied)
      var base = NSColor(srgbRed: 0.70, green: 0.84, blue: 1, alpha: 1)
      NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
        let c = active ? NSColor.selectedTextBackgroundColor : NSColor.unemphasizedSelectedTextBackgroundColor
        if let rgb = c.usingColorSpace(.sRGB) { base = rgb }
      }
      fill(s, dark ? NSColor.systemBlue.withAlphaComponent(0.42) : base, radius: 0)
    }
    if let hl = highlight, hl.page == i, highlightAlpha > 0 {
      NSColor.systemYellow.withAlphaComponent(0.4 * highlightAlpha).setFill()
      NSBezierPath(roundedRect: hl.rect, xRadius: 3, yRadius: 3).fill()
    }
  }

  private func evict() {
    guard cache.count > 24 else { return }
    let vis = visibleRect
    let keep = Set(frames.indices.filter { frames[$0].intersects(vis.insetBy(dx: 0, dy: -vis.height * 2)) })
    for k in cache.keys where !keep.contains(k) { cache.removeValue(forKey: k) }
  }

  /// Bitmap of a page for "Copy Page as Image" (always on white paper).
  func pageImage(_ i: Int, scale: CGFloat = 3) -> NSImage? {
    guard let page = doc?.page(at: i), let img = renderPage(page, size: pageSize(page), scale: scale) else { return nil }
    return NSImage(cgImage: img, size: pageSize(page))
  }

  // MARK: content under the pointer (double-click → source)

  /// The visual line or object (text line, equation, figure, table row...) under `p`, as a rect in
  /// view coordinates, or nil if there is no content within a few points of `p` (blank margins,
  /// gaps between paragraphs, outside the page). Works on the page as rendered on screen: "content"
  /// is any pixel that differs clearly from the page's background colour (taken from its edges),
  /// so it also works for coloured slides, boxes and dark mode.
  func contentBlock(at p: NSPoint) -> (page: Int, rect: NSRect)? {
    guard let i = pageIndex(at: p), let doc, let page = doc.page(at: i) else { return nil }
    let f = frames[i]
    var img = cache[i]?.image
    if img == nil { img = renderPage(page, size: f.size, scale: 2) }
    guard let img, let cf = img.dataProvider?.data else { return nil }

    // Coarse ink map: one cell per point, for a band of the page around the pointer.
    let gw = Int(f.width.rounded(.up))
    let py = Int(p.y - f.minY), pxp = Int(p.x - f.minX)
    let top0 = max(0, py - 140), bot0 = min(Int(f.height) - 1, py + 140)
    let gh = bot0 - top0 + 1
    guard gw > 0, gh > 0 else { return nil }
    var grid = [Bool](repeating: false, count: gw * gh)
    let ok: Bool = withExtendedLifetime(cf) {  // keep the pixel buffer alive while reading it
      guard let base = CFDataGetBytePtr(cf) else { return false }
      let w = img.width, h = img.height, bpr = img.bytesPerRow
      let s = CGFloat(w) / f.width  // pixels per point
      @inline(__always) func px(_ x: Int, _ y: Int) -> (Int, Int, Int) {
        let o = y * bpr + x * 4
        return (Int(base[o]), Int(base[o + 1]), Int(base[o + 2]))
      }
      @inline(__always) func dist(_ a: (Int, Int, Int), _ b: (Int, Int, Int)) -> Int {
        abs(a.0 - b.0) + abs(a.1 - b.1) + abs(a.2 - b.2)
      }
      // background = most common colour around the page's edges (white paper, or a slide's
      // background even when a title bar runs along the top)
      let inset = max(1, Int(2 * s))
      var samples: [(Int, Int, Int)] = []
      for k in 0..<10 {
        let fx = inset + (w - 1 - 2 * inset) * k / 9, fy = inset + (h - 1 - 2 * inset) * k / 9
        samples += [px(fx, inset), px(fx, h - 1 - inset), px(inset, fy), px(w - 1 - inset, fy)]
      }
      let bg = samples.max { a, b in
        samples.filter { dist($0, a) < 30 }.count < samples.filter { dist($0, b) < 30 }.count
      }!
      for gy in 0..<gh {
        let y0 = min(h - 1, Int(CGFloat(gy + top0) * s)), y1 = min(h, max(y0 + 1, Int(CGFloat(gy + top0 + 1) * s)))
        for gx in 0..<gw {
          let x0 = min(w - 1, Int(CGFloat(gx) * s)), x1 = min(w, max(x0 + 1, Int(CGFloat(gx + 1) * s)))
          var found = false
          var yy = y0
          while yy < y1 && !found {
            var xx = x0
            while xx < x1 { if dist(px(xx, yy), bg) > 90 { found = true; break }; xx += 1 }
            yy += 1
          }
          grid[gy * gw + gx] = found
        }
      }
      return true
    }
    guard ok else { return nil }
    @inline(__always) func ink(_ x: Int, _ y: Int) -> Bool { x >= 0 && x < gw && y >= 0 && y < gh && grid[y * gw + x] }

    // 1. nearest content within 8 pt of the pointer, else: not clickable
    let cy = py - top0
    var seed: (Int, Int)?
    var best = Int.max
    for y in (cy - 8)...(cy + 8) {
      for x in (pxp - 8)...(pxp + 8) where ink(x, y) {
        let d = (x - pxp) * (x - pxp) + (y - cy) * (y - cy)
        if d < best { best = d; seed = (x, y) }
      }
    }
    guard let seed, best <= 64 else { return nil }

    // 2. grow through nearby content: across word gaps (reach pt sideways), but only through
    //    touching rows vertically, so the blank leading between lines separates them.
    func grow(reach: Int, vreach: Int) -> (Int, Int, Int, Int) {
      var seen = [Bool](repeating: false, count: gw * gh)
      var stack = [seed]
      seen[seed.1 * gw + seed.0] = true
      var minX = seed.0, maxX = seed.0, minY = seed.1, maxY = seed.1
      while let (x, y) = stack.popLast() {
        minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        if maxY - minY > 220 { break }  // a page-sized figure: enough
        for dy in -vreach...vreach {
          for dx in -reach...reach where ink(x + dx, y + dy) && !seen[(y + dy) * gw + x + dx] {
            seen[(y + dy) * gw + x + dx] = true
            stack.append((x + dx, y + dy))
          }
        }
      }
      return (minX, minY, maxX, maxY)
    }
    var b = grow(reach: 8, vreach: 1)
    let height = b.3 - b.1 + 1
    if height > 13 {  // taller than a text line: display maths, a figure... gaps scale with size
      b = grow(reach: min(40, max(8, height * 3 / 2)), vreach: 2)
    }
    let rect = NSRect(x: f.minX + CGFloat(b.0), y: f.minY + CGFloat(b.1 + top0),
                      width: CGFloat(b.2 - b.0 + 1), height: CGFloat(b.3 - b.1 + 1))
      .insetBy(dx: -2.5, dy: -2).intersection(f)
    return (i, rect)
  }

  // MARK: hit testing

  func link(at p: NSPoint) -> PDFAnnotation? {
    guard let i = pageIndex(at: p), let page = doc?.page(at: i),
          let a = page.annotation(at: pagePoint(p, page: i)) else { return nil }
    return (a.url != nil || a.destination != nil || a.action != nil) ? a : nil
  }

  func highlightID(at p: NSPoint) -> UUID? {
    guard let i = pageIndex(at: p) else { return nil }
    let pp = pagePoint(p, page: i)
    return highlights.last { $0.page == i && $0.rects.contains { $0.insetBy(dx: -1, dy: -1).contains(pp) } }?.id
  }

  // MARK: mouse

  // Cursor: the text cursor (I-beam) everywhere on a page, like a text view; a hand over links.
  // Cursor rects keep it right while scrolling and zooming; mouse moves add the hand on links.
  override func resetCursorRects() {
    for f in frames { addCursorRect(f, cursor: .iBeam) }
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    for t in trackingAreas { removeTrackingArea(t) }
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                   owner: self, userInfo: nil))
  }

  override func mouseMoved(with event: NSEvent) { updateCursor(convert(event.locationInWindow, from: nil)) }

  private func updateCursor(_ p: NSPoint) {
    if link(at: p) != nil { NSCursor.pointingHand.set() }
    else if pageIndex(at: p) != nil { NSCursor.iBeam.set() }
    else { NSCursor.arrow.set() }
  }

  override func mouseDown(with event: NSEvent) {
    (NSApp.delegate as? AppDelegate)?.userInteracted = true
    window?.makeFirstResponder(self)
    let p = convert(event.locationInWindow, from: nil)
    dragging = false
    downPoint = p
    // Option + double/triple-click: select a word / line
    if event.modifierFlags.contains(.option), event.clickCount >= 2 {
      pendingClick?.cancel()
      if let i = pageIndex(at: p), let page = doc?.page(at: i) {
        let pp = pagePoint(p, page: i)
        selection = event.clickCount >= 3 ? page.selectionForLine(at: pp) : page.selectionForWord(at: pp)
      }
      return
    }
    // Double-click / Cmd-click: jump to the source line (SyncTeX)
    if event.clickCount >= 2 || event.modifierFlags.contains(.command) {
      pendingClick?.cancel()
      pendingClick = nil
      if event.clickCount <= 2 { onDoubleClick?(p) }
      return
    }
    // Shift-click: extend the selection from where it started
    if event.modifierFlags.contains(.shift), let a = anchor, let b = nearestPagePoint(p) {
      selection = makeSelection(a, b)
      dragging = true
      return
    }
    anchor = nearestPagePoint(p)
  }

  override func mouseDragged(with event: NSEvent) {
    guard let a = anchor, !event.modifierFlags.contains(.command) else { return }
    let p = convert(event.locationInWindow, from: nil)
    if !dragging && hypot(p.x - downPoint.x, p.y - downPoint.y) < 3 { return }
    dragging = true
    pendingClick?.cancel()
    NSCursor.iBeam.set() // also when the drag runs off the page
    if let b = nearestPagePoint(p) { selection = makeSelection(a, b) }
    autoscroll(with: event)
  }

  override func mouseUp(with event: NSEvent) {
    if dragging { dragging = false; return }
    guard event.clickCount == 1, !event.modifierFlags.contains(.command), !event.modifierFlags.contains(.option)
    else { return }
    if selection != nil { selection = nil }
    let p = convert(event.locationInWindow, from: nil)
    let work = DispatchWorkItem { [weak self] in self?.onClick?(p) }
    pendingClick = work
    DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
  }

  private func makeSelection(_ a: (page: Int, point: NSPoint), _ b: (page: Int, point: NSPoint)) -> PDFSelection? {
    guard let doc, let pa = doc.page(at: a.page), let pb = doc.page(at: b.page) else { return nil }
    let (s, e) = a.page <= b.page ? (a, b) : (b, a)
    let (ps, pe) = a.page <= b.page ? (pa, pb) : (pb, pa)
    let sel = doc.selection(from: ps, at: s.point, to: pe, at: e.point)
    return (sel?.string ?? "").isEmpty ? nil : sel
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    let p = convert(event.locationInWindow, from: nil)
    return onMenu?(event, p)
  }

  override func keyDown(with event: NSEvent) {
    if onKey?(event) != true { super.keyDown(with: event) }
  }

  override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
  override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
}

/// Keeps a document that is narrower/shorter than the window centred.
final class CenteringClipView: NSClipView {
  override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
    var r = super.constrainBoundsRect(proposedBounds)
    guard let doc = documentView else { return r }
    if r.width > doc.frame.width { r.origin.x = (doc.frame.width - r.width) / 2 }
    if r.height > doc.frame.height { r.origin.y = (doc.frame.height - r.height) / 2 }
    return r
  }
}
