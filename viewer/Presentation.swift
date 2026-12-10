// Presentation mode: one page at a time, full screen, on black. For beamer slides.

import Cocoa
import PDFKit

private final class PresentationWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
}

private final class PresentationView: NSView {
  var doc: PDFDocument
  var index: Int { didSet { needsDisplay = true } }
  var blank = false { didSet { needsDisplay = true } }
  var onKey: ((NSEvent) -> Void)?
  var onClick: ((NSEvent) -> Void)?
  private var cache: [Int: CGImage] = [:]
  private var cacheSize = NSSize.zero

  init(doc: PDFDocument, index: Int) {
    self.doc = doc
    self.index = index
    super.init(frame: .zero)
  }
  required init?(coder: NSCoder) { fatalError() }

  override var acceptsFirstResponder: Bool { true }
  override var isOpaque: Bool { true }

  func reset(_ d: PDFDocument) {
    doc = d
    cache.removeAll()
    index = min(index, d.pageCount - 1)
  }

  private func placement(_ page: PDFPage) -> NSRect {
    let s = pageSize(page)
    let k = min(bounds.width / s.width, bounds.height / s.height)
    let w = s.width * k, h = s.height * k
    return NSRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h).integral
  }

  private func image(_ i: Int) -> CGImage? {
    if cacheSize != bounds.size { cache.removeAll(); cacheSize = bounds.size }
    if let img = cache[i] { return img }
    guard let page = doc.page(at: i) else { return nil }
    let img = renderPage(page, size: placement(page).size, scale: window?.backingScaleFactor ?? 2)
    cache[i] = img
    if cache.count > 6 { for k in cache.keys where abs(k - i) > 2 { cache.removeValue(forKey: k) } }
    return img
  }

  override func draw(_ dirtyRect: NSRect) {
    NSColor.black.setFill()
    bounds.fill()
    guard !blank, let page = doc.page(at: index), let img = image(index),
          let ctx = NSGraphicsContext.current?.cgContext else { return }
    ctx.interpolationQuality = .high
    ctx.draw(img, in: placement(page))
    // render the next slide while you talk, so going forward is instant
    let next = index + 1
    if next < doc.pageCount, cache[next] == nil {
      DispatchQueue.main.async { [weak self] in _ = self?.image(next) }
    }
  }

  override func keyDown(with event: NSEvent) { onKey?(event) }
  override func mouseDown(with event: NSEvent) { onClick?(event) }
  override func rightMouseDown(with event: NSEvent) { onClick?(event) }
}

final class PresentationController: NSObject, NSWindowDelegate {
  private let window: PresentationWindow
  private let view: PresentationView
  private var number = ""
  var onExit: ((Int) -> Void)?

  init(doc: PDFDocument, start: Int, screen: NSScreen) {
    view = PresentationView(doc: doc, index: max(0, min(start, doc.pageCount - 1)))
    window = PresentationWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    super.init()
    window.isReleasedWhenClosed = false
    window.backgroundColor = .black
    window.collectionBehavior = [.fullScreenAuxiliary, .canJoinAllSpaces]
    window.contentView = view
    window.delegate = self
    window.setFrame(screen.frame, display: false)
    view.onKey = { [weak self] e in self?.key(e) }
    view.onClick = { [weak self] e in
      if e.type == .rightMouseDown || e.modifierFlags.contains(.shift) { self?.step(-1) } else { self?.step(1) }
    }
  }

  func start() {
    NSApp.presentationOptions = [.hideDock, .hideMenuBar]
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(view)
    NSApp.activate()
    NSCursor.setHiddenUntilMouseMoves(true)
  }

  /// The document was recompiled while presenting.
  func update(_ doc: PDFDocument) { view.reset(doc) }

  private func step(_ d: Int) {
    view.blank = false
    view.index = max(0, min(view.doc.pageCount - 1, view.index + d))
    NSCursor.setHiddenUntilMouseMoves(true)
  }

  private func key(_ e: NSEvent) {
    let ch = e.charactersIgnoringModifiers ?? ""
    if let c = ch.first, c.isNumber { number.append(c); return } // "12⏎" jumps to slide 12
    switch (e.keyCode, ch) {
    case (53, _), (_, "q"): finish()
    case (36, _), (76, _):
      if let n = Int(number) { number = ""; view.blank = false; view.index = max(0, min(view.doc.pageCount - 1, n - 1)) }
      else { step(1) }
    case (124, _), (125, _), (121, _), (49, _), (_, "j"), (_, "l"), (_, "n"): step(e.modifierFlags.contains(.shift) ? -1 : 1)
    case (123, _), (126, _), (116, _), (51, _), (_, "k"), (_, "h"), (_, "p"): step(-1)
    case (115, _), (_, "g"): view.index = 0
    case (119, _), (_, "G"): view.index = view.doc.pageCount - 1
    case (_, "b"), (_, "."): view.blank.toggle() // black screen
    default: break
    }
    if !(ch.first?.isNumber ?? false) && e.keyCode != 36 && e.keyCode != 76 { number = "" }
  }

  func finish() {
    NSApp.presentationOptions = []
    window.orderOut(nil)
    onExit?(view.index)
    onExit = nil
  }

  func windowDidResignKey(_ notification: Notification) {
    // switched to another app (⌘-Tab): leave the screen to it
    if window.isVisible { finish() }
  }
}
