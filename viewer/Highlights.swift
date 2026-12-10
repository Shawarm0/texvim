// Persistent text highlights. They live outside the project (Application Support), keyed by the
// PDF's path, and are anchored by their *text*: after a recompile each highlight is found again
// (nearest occurrence to where it was), so it follows the text when the layout changes.

import Cocoa
import CryptoKit
import PDFKit

enum HighlightColor: String, Codable, CaseIterable {
  case yellow, green, blue, pink, purple

  var title: String { rawValue.capitalized }
  /// Colour multiplied onto a white page (the text underneath stays black).
  var paper: NSColor {
    switch self {
    case .yellow: return NSColor(srgbRed: 1.00, green: 0.90, blue: 0.36, alpha: 1)
    case .green: return NSColor(srgbRed: 0.62, green: 0.91, blue: 0.62, alpha: 1)
    case .blue: return NSColor(srgbRed: 0.62, green: 0.80, blue: 1.00, alpha: 1)
    case .pink: return NSColor(srgbRed: 1.00, green: 0.67, blue: 0.83, alpha: 1)
    case .purple: return NSColor(srgbRed: 0.80, green: 0.71, blue: 1.00, alpha: 1)
    }
  }
  /// Translucent version for the dark (inverted) page.
  var dark: NSColor {
    switch self {
    case .yellow: return NSColor(srgbRed: 0.95, green: 0.78, blue: 0.10, alpha: 0.38)
    case .green: return NSColor(srgbRed: 0.25, green: 0.80, blue: 0.35, alpha: 0.36)
    case .blue: return NSColor(srgbRed: 0.25, green: 0.55, blue: 1.00, alpha: 0.42)
    case .pink: return NSColor(srgbRed: 1.00, green: 0.35, blue: 0.62, alpha: 0.40)
    case .purple: return NSColor(srgbRed: 0.62, green: 0.45, blue: 1.00, alpha: 0.42)
    }
  }
  /// Small round swatch for menus and the sidebar.
  var swatch: NSImage {
    let img = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { r in
      self.paper.setFill()
      NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5)).fill()
      NSColor.black.withAlphaComponent(0.25).setStroke()
      NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
      return true
    }
    return img
  }
}

struct Highlight: Codable {
  var id = UUID()
  var text: String       // as shown and copied (lines joined, hyphenation undone)
  var raw: String? = nil // as it appears in the PDF: used to find it again after a recompile
  var page: Int          // 0-based page index where it was last found
  var rects: [CGRect]    // line rectangles in PDF page space (origin bottom-left)
  var color: HighlightColor
  var created = Date()
  /// False when the text could not be found after the last recompile (shown at its old place).
  var found = true

  enum CodingKeys: String, CodingKey { case id, text, raw, page, rects, color, created }
}

final class HighlightStore {
  let pdfPath: String
  private(set) var items: [Highlight] = []
  private let file: URL

  init(pdfPath: String) {
    self.pdfPath = pdfPath
    let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("TexView/Highlights", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let hash = SHA256.hash(data: Data(pdfPath.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
    let base = (URL(fileURLWithPath: pdfPath).deletingPathExtension().lastPathComponent)
      .replacingOccurrences(of: "/", with: "_")
    file = dir.appendingPathComponent("\(base)-\(hash).json")
    load()
  }

  private struct Saved: Codable { var pdf: String; var highlights: [Highlight] }

  private func load() {
    guard let data = try? Data(contentsOf: file) else { return }
    let dec = JSONDecoder()
    dec.dateDecodingStrategy = .iso8601
    if let saved = try? dec.decode(Saved.self, from: data) {
      items = saved.highlights
    } else {
      // unreadable (e.g. written by a newer version): keep it aside rather than overwrite it
      try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("unreadable"))
    }
  }

  func save() {
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    enc.dateEncodingStrategy = .iso8601
    if items.isEmpty { try? FileManager.default.removeItem(at: file); return }
    if let data = try? enc.encode(Saved(pdf: pdfPath, highlights: items)) { try? data.write(to: file, options: .atomic) }
  }

  func add(_ h: Highlight) { items.append(h); sortItems(); save() }

  func remove(id: UUID) { items.removeAll { $0.id == id }; save() }

  func recolor(id: UUID, _ c: HighlightColor) {
    if let i = items.firstIndex(where: { $0.id == id }) { items[i].color = c; save() }
  }

  func removeAll() { items.removeAll(); save() }

  private func sortItems() {
    items.sort { a, b in
      if a.page != b.page { return a.page < b.page }
      return (a.rects.first?.maxY ?? 0) > (b.rects.first?.maxY ?? 0) // top of the page first
    }
  }

  /// After a recompile: find each highlight's text again in the new document.
  func resolve(in doc: PDFDocument) {
    for i in items.indices {
      let h = items[i]
      var hits: [PDFSelection] = []
      for source in [h.raw, h.text].compactMap({ $0 }) where hits.isEmpty {
        let query = source.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if !query.isEmpty { hits = doc.findString(query, withOptions: []) }
      }
      if hits.isEmpty { hits = prefixHits(h, in: doc) }
      let oldTop = h.rects.first.map { CGPoint(x: $0.minX, y: $0.maxY) } ?? .zero
      var best: (score: CGFloat, page: Int, rects: [CGRect])?
      for sel in hits {
        guard let p = sel.pages.first else { continue }
        let pi = doc.index(for: p)
        let rects = lineRects(sel, page: p)
        guard let first = rects.first else { continue }
        let d = hypot(first.minX - oldTop.x, first.maxY - oldTop.y)
        let score = CGFloat(abs(pi - h.page)) * 5000 + d
        if best == nil || score < best!.score { best = (score, pi, rects) }
      }
      if let best {
        items[i].page = best.page
        items[i].rects = best.rects
        items[i].found = true
      } else {
        items[i].found = false
      }
    }
    sortItems()
    save()
  }

  /// The highlighted text itself was edited: find its first few words and cover as many
  /// characters from there as the highlight had.
  private func prefixHits(_ h: Highlight, in doc: PDFDocument) -> [PDFSelection] {
    let words = (h.raw ?? h.text).split(whereSeparator: \.isWhitespace)
    let length = words.joined(separator: " ").utf16.count
    for n in [6, 4] where words.count > n {
      let prefix = words.prefix(n).joined(separator: " ")
      let found = doc.findString(prefix, withOptions: [])
      guard !found.isEmpty else { continue }
      return found.compactMap { s -> PDFSelection? in
        guard let p = s.pages.first else { return nil }
        let r = s.range(at: 0, on: p)
        guard r.location != NSNotFound else { return nil }
        let end = min(r.location + length, p.numberOfCharacters) - 1
        return doc.selection(from: p, atCharacterIndex: r.location, to: p, atCharacterIndex: max(end, r.location))
      }
    }
    return []
  }

  /// A copy of the document with the highlights added as real PDF highlight annotations.
  func annotatedCopy(of doc: PDFDocument) -> PDFDocument? {
    guard let data = doc.dataRepresentation(), let copy = PDFDocument(data: data) else { return nil }
    for h in items where h.found {
      guard let page = copy.page(at: h.page) else { continue }
      for r in h.rects {
        let a = PDFAnnotation(bounds: r, forType: .highlight, withProperties: nil)
        a.color = h.color.paper.withAlphaComponent(0.6)
        a.contents = h.text
        a.quadrilateralPoints = [
          NSValue(point: NSPoint(x: 0, y: r.height)), NSValue(point: NSPoint(x: r.width, y: r.height)),
          NSValue(point: NSPoint(x: 0, y: 0)), NSValue(point: NSPoint(x: r.width, y: 0)),
        ]
        page.addAnnotation(a)
      }
    }
    return copy
  }
}

/// The rectangles of a selection, one per line, on `page` (PDF page space).
/// PDFKit's own line boxes hug whatever glyphs a line happens to contain (some are x-height
/// tall, some reach the descenders), so highlights came out uneven, with ascenders poking out.
/// Instead every line gets the same band for its font size: from the descender to just above
/// the ascender, measured from the baseline (the typical bottom of the line's letters).
func lineRects(_ sel: PDFSelection, page: PDFPage) -> [CGRect] {
  let text = (page.string ?? "") as NSString
  func median(_ v: [CGFloat]) -> CGFloat? { v.isEmpty ? nil : v.sorted()[v.count / 2] }
  return sel.selectionsByLine().compactMap { line in
    let b = line.bounds(for: page)
    guard b.width > 0.5, b.height > 0.5 else { return nil }
    var sizes: [CGFloat] = []
    if let a = line.attributedString {
      a.enumerateAttribute(.font, in: NSRange(location: 0, length: a.length)) { v, r, _ in
        if let f = v as? NSFont { sizes += Array(repeating: f.pointSize, count: r.length) }
      }
    }
    let fs = median(sizes) ?? max(b.height * 1.6, 8)
    var bottoms: [CGFloat] = []
    let r = line.range(at: 0, on: page)
    if r.location != NSNotFound, r.location + r.length <= text.length {
      for i in r.location..<(r.location + r.length) {
        guard let u = UnicodeScalar(text.character(at: i)), CharacterSet.letters.contains(u) else { continue }
        let c = page.characterBounds(at: i)
        // only glyphs that really are on this line
        guard c.height > 0, abs(c.midY - b.midY) < fs, c.midX >= b.minX - 1, c.midX <= b.maxX + 1 else { continue }
        bottoms.append(c.minY)
      }
    }
    guard let base = median(bottoms) else { return b.insetBy(dx: -0.5, dy: -1) }
    return CGRect(x: b.minX - 0.5, y: base - 0.26 * fs, width: b.width + 1, height: 1.06 * fs)
  }
}

/// Text of a selection with line breaks inside paragraphs joined, and words hyphenated across
/// lines put back together: what you want when pasting into another document. A line that ends
/// well short of the column (end of a paragraph, list item, heading) keeps its line break, and a
/// clearly larger gap between lines becomes a blank line.
func reflowedText(_ sel: PDFSelection) -> String {
  struct Line { let s: String; let r: CGRect; let page: PDFPage }
  let lines: [Line] = sel.selectionsByLine().compactMap { l in
    guard let p = l.pages.first else { return nil }
    let s = (l.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return s.isEmpty ? nil : Line(s: s, r: l.bounds(for: p), page: p)
  }
  guard let first = lines.first else { return "" }
  func sameColumn(_ a: Line, _ b: Line) -> Bool {
    a.page == b.page && b.r.midY < a.r.midY && max(a.r.minX, b.r.minX) < min(a.r.maxX, b.r.maxX)
  }
  let pairs = zip(lines, lines.dropFirst()).filter { sameColumn($0.0, $0.1) }
  let pitches = pairs.map { $0.0.r.midY - $0.1.r.midY }.sorted()
  let pitch = pitches.isEmpty ? nil : pitches[pitches.count / 2]
  var out = first.s
  for k in 1..<lines.count {
    let a = lines[k - 1], b = lines[k]
    if sameColumn(a, b) {
      if let pitch, a.r.midY - b.r.midY > pitch * 1.45 { out += "\n\n"; out += b.s; continue }
      // `a` ends well before its neighbours do: the end of a paragraph, a list item, a heading
      var edge = b.r.maxX
      if k >= 2, sameColumn(lines[k - 2], a) { edge = max(edge, lines[k - 2].r.maxX) }
      if a.r.maxX < edge - 14 { out += "\n"; out += b.s; continue }
    }
    if out.hasSuffix("-"), b.s.first?.isLowercase == true, out.dropLast().last?.isLetter == true {
      out.removeLast() // "typo-" + "graphy" -> "typography"
    } else {
      out += " "
    }
    out += b.s
  }
  return out
}
