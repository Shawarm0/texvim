// One window per PDF: sidebar + pages, toolbar with search, and everything you can do to the
// document (zoom, navigation, search, selection, highlights, SyncTeX both ways).

import Cocoa
import PDFKit
import UniformTypeIdentifiers

enum FitMode: String { case width, page, none }

/// The pages area: the scroll view plus a small page-number badge shown while you scroll.
final class ContentController: NSViewController {
  let scroll = NSScrollView()
  private let badge = NSVisualEffectView()
  private let badgeLabel = NSTextField(labelWithString: "")
  private var hideWork: DispatchWorkItem?

  override func loadView() {
    let v = NSView(frame: NSRect(x: 0, y: 0, width: 700, height: 900))
    scroll.frame = v.bounds
    scroll.autoresizingMask = [.width, .height]
    v.addSubview(scroll)

    badge.material = .hudWindow
    badge.blendingMode = .withinWindow
    badge.state = .active
    badge.wantsLayer = true
    badge.layer?.cornerRadius = 9
    badge.alphaValue = 0
    badgeLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
    badgeLabel.textColor = .labelColor
    for x in [badge, badgeLabel] as [NSView] { x.translatesAutoresizingMaskIntoConstraints = false }
    badge.addSubview(badgeLabel)
    v.addSubview(badge)
    NSLayoutConstraint.activate([
      badgeLabel.leadingAnchor.constraint(equalTo: badge.leadingAnchor, constant: 14),
      badgeLabel.trailingAnchor.constraint(equalTo: badge.trailingAnchor, constant: -14),
      badgeLabel.topAnchor.constraint(equalTo: badge.topAnchor, constant: 6),
      badgeLabel.bottomAnchor.constraint(equalTo: badge.bottomAnchor, constant: -6),
      badge.centerXAnchor.constraint(equalTo: v.centerXAnchor),
      badge.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -22),
    ])
    view = v
  }

  func flashBadge(_ text: String) {
    badgeLabel.stringValue = text
    hideWork?.cancel()
    badge.alphaValue = 1
    let w = DispatchWorkItem { [weak self] in
      NSAnimationContext.runAnimationGroup { ctx in
        ctx.duration = 0.35
        self?.badge.animator().alphaValue = 0
      }
    }
    hideWork = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: w)
  }
}

final class ViewerController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSSearchFieldDelegate,
  SidebarDelegate, NSMenuItemValidation {
  let url: URL
  let pages = PagesView()
  let content = ContentController()
  let sidebar = SidebarController()
  let split = NSSplitViewController()
  var scroll: NSScrollView { content.scroll }
  let store: HighlightStore

  var fitMode: FitMode = .width
  var nvim = "/opt/homebrew/bin/nvim"
  var appname = "nvim"
  var editorPID: pid_t = 0
  private var fadeTimer: Timer?

  /// Colour used by H / the toolbar button: the last one you picked.
  var highlightColor = HighlightColor(rawValue: UserDefaults.standard.string(forKey: "highlightColor") ?? "") ?? .yellow {
    didSet { UserDefaults.standard.set(highlightColor.rawValue, forKey: "highlightColor") }
  }

  // search
  private var searchItem: NSSearchToolbarItem?
  private var searchField: NSSearchField? { searchItem?.searchField }
  private var matches: [(page: Int, rects: [CGRect])] = []
  private var matchIndex = -1
  private(set) var query = ""
  private var searchWork: DispatchWorkItem?

  // history (⌘[ / ⌘], ⌃O / ⌃I) and vim-style counts ("12G")
  private struct Spot { var page: Int; var frac: CGFloat }
  private var back: [Spot] = [], forward: [Spot] = []
  private var count = ""
  private var lastPage = -1
  private var presentation: PresentationController?
  private var printDoc: PDFDocument?

  init(url: URL) {
    self.url = url
    store = HighlightStore(pdfPath: url.path)
    let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    let rect = NSRect(x: screen.midX, y: screen.minY, width: screen.width / 2, height: screen.height)
    let win = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                       backing: .buffered, defer: false)
    win.title = url.lastPathComponent
    win.representedURL = url
    win.isReleasedWhenClosed = false
    win.tabbingMode = .disallowed
    win.collectionBehavior.insert(.fullScreenPrimary)
    super.init(window: win)
    win.delegate = self

    // sidebar | pages
    let sideItem = NSSplitViewItem(sidebarWithViewController: sidebar)
    sideItem.minimumThickness = 190
    sideItem.maximumThickness = 420
    sideItem.canCollapse = true
    sideItem.isCollapsed = !UserDefaults.standard.bool(forKey: "sidebarShown")
    split.addSplitViewItem(sideItem)
    split.addSplitViewItem(NSSplitViewItem(viewController: content))
    split.splitView.autosaveName = "TexViewSplit"
    sidebar.delegate = self
    win.contentViewController = split
    win.setFrame(rect, display: false)
    win.setFrameAutosaveName("TexViewWindow")

    let tb = NSToolbar(identifier: "TexViewToolbar")
    tb.delegate = self
    tb.displayMode = .iconOnly
    tb.allowsUserCustomization = true
    tb.autosavesConfiguration = true
    win.toolbar = tb
    win.toolbarStyle = .unified

    let clip = CenteringClipView()
    clip.drawsBackground = true
    clip.backgroundColor = .underPageBackgroundColor
    clip.postsBoundsChangedNotifications = true
    scroll.contentView = clip
    scroll.hasVerticalScroller = true
    scroll.hasHorizontalScroller = true
    scroll.autohidesScrollers = true
    scroll.scrollerStyle = NSScroller.preferredScrollerStyle
    scroll.allowsMagnification = true
    scroll.minMagnification = 0.2
    scroll.maxMagnification = 8
    scroll.backgroundColor = .underPageBackgroundColor
    scroll.documentView = pages
    scroll.postsFrameChangedNotifications = true

    pages.onDoubleClick = { [weak self] p in self?.inverseSearch(at: p) }
    pages.onClick = { [weak self] p in self?.followLink(at: p) }
    pages.onKey = { [weak self] e in self?.handleKey(e) ?? false }
    pages.onMenu = { [weak self] e, p in self?.contextMenu(at: p) }
    pages.dark = UserDefaults.standard.bool(forKey: "dark")

    let nc = NotificationCenter.default
    nc.addObserver(self, selector: #selector(scrollerStyleChanged(_:)),
                   name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
    nc.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
      self?.updateStatus()
    }
    nc.addObserver(forName: NSView.frameDidChangeNotification, object: scroll, queue: .main) { [weak self] _ in
      // window resized, or the sidebar opened/closed
      guard let self else { return }
      if self.fitMode != .none { self.applyFit() }
      self.pages.needsDisplay = true
    }
    nc.addObserver(forName: NSScrollView.willStartLiveMagnifyNotification, object: scroll, queue: .main) { [weak self] _ in
      self?.pages.liveMagnify = true
      self?.fitMode = .none
    }
    nc.addObserver(forName: NSScrollView.didEndLiveMagnifyNotification, object: scroll, queue: .main) { [weak self] _ in
      self?.pages.liveMagnify = false
      self?.pages.needsDisplay = true
    }
  }

  required init?(coder: NSCoder) { fatalError() }

  // MARK: loading

  private func loadDocument() -> PDFDocument? {
    guard let data = try? Data(contentsOf: url), let d = PDFDocument(data: withRealSpaceWidths(data)), d.pageCount > 0 else { return nil }
    return d
  }

  private var stateKey: String { "state:" + url.path }

  @discardableResult
  func firstLoad() -> Bool {
    guard let d = loadDocument() else { return false }
    let saved = UserDefaults.standard.dictionary(forKey: stateKey)
    pages.twoUp = saved?["twoUp"] as? Bool ?? false
    pages.replace(with: d, visible: NSRect(x: 0, y: 0, width: 2000, height: 3000))
    documentChanged(d)
    fitMode = FitMode(rawValue: saved?["fit"] as? String ?? "") ?? .width
    if fitMode == .none, let m = saved?["mag"] as? Double { scroll.magnification = m } else { applyFit() }
    if let p = saved?["page"] as? Int, let f = saved?["frac"] as? Double, p < d.pageCount {
      go(Spot(page: p, frac: f), record: false)
    } else {
      scroll.contentView.scroll(to: .zero)
      scroll.reflectScrolledClipView(scroll.contentView)
    }
    updateStatus()
    return true
  }

  /// Flicker-free reload: same scroll position, same zoom, finished pages swapped in one frame.
  func reload() {
    guard let d = loadDocument() else { return }
    let clip = scroll.contentView
    let origin = clip.bounds.origin
    let visible = clip.documentVisibleRect
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    pages.replace(with: d, visible: visible)
    if fitMode == .width { applyFit() }
    let constrained = clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size))
    clip.setBoundsOrigin(constrained.origin)
    scroll.reflectScrolledClipView(clip)
    documentChanged(d)
    pages.displayIfNeeded()
    CATransaction.commit()
    presentation?.update(d)
    updateStatus()
  }

  /// Things that follow the document: highlights re-anchored, sidebar, search results.
  private func documentChanged(_ d: PDFDocument) {
    store.resolve(in: d)
    refreshHighlights()
    sidebar.setDocument(d)
    if !query.isEmpty { find(query, jump: false) }
  }

  func saveState() {
    let s = currentSpot()
    UserDefaults.standard.set([
      "page": s.page, "frac": Double(s.frac), "fit": fitMode.rawValue,
      "mag": Double(scroll.magnification), "twoUp": pages.twoUp,
    ] as [String: Any], forKey: stateKey)
  }

  // MARK: zoom

  private var available: NSSize {
    // the area left for pages once the vertical scroller is shown (classic scroll bars take
    // space, overlay ones don't), so fitting never flips scrollers on/off afterwards
    NSScrollView.contentSize(
      forFrameSize: scroll.frame.size, horizontalScrollerClass: nil, verticalScrollerClass: NSScroller.self,
      borderType: scroll.borderType, controlSize: .regular, scrollerStyle: scroll.scrollerStyle)
  }

  private func setMag(_ m: CGFloat) {
    scroll.magnification = max(scroll.minMagnification, min(scroll.maxMagnification, m))
  }

  func applyFit() {
    guard pages.frame.width > 0, !pages.frames.isEmpty else { return }
    let a = available
    switch fitMode {
    case .width:
      setMag((a.width - 1) / pages.frame.width)
    case .page:
      let i = currentPage
      let f = pages.frames[i]
      setMag(min((a.width - 1) / pages.frame.width, (a.height - 4) / (f.height + pages.gap * 2)))
      let clip = scroll.contentView
      scrollToY(f.midY - clip.bounds.height / 2)
    case .none: break
    }
    pages.needsDisplay = true
  }

  func setFit(_ m: FitMode) { fitMode = m; applyFit() }

  func zoom(_ factor: CGFloat) {
    fitMode = .none
    let clip = scroll.contentView
    scroll.setMagnification(scroll.magnification * factor, centeredAt: NSPoint(x: clip.bounds.midX, y: clip.bounds.midY))
    pages.needsDisplay = true
  }

  @objc func zoomIn(_ sender: Any?) { zoom(1.2) }
  @objc func zoomOut(_ sender: Any?) { zoom(1 / 1.2) }
  @objc func zoomFit(_ sender: Any?) { setFit(.width) }
  @objc func zoomFitPage(_ sender: Any?) { setFit(.page) }
  @objc func zoomActual(_ sender: Any?) {
    fitMode = .none
    let clip = scroll.contentView
    scroll.setMagnification(1, centeredAt: NSPoint(x: clip.bounds.midX, y: clip.bounds.midY))
    pages.needsDisplay = true
  }

  @objc func zoomGroup(_ sender: NSToolbarItemGroup) {
    sender.selectedIndex == 0 ? zoom(1 / 1.2) : zoom(1.2)
  }

  // MARK: view options

  @objc func toggleDark(_ sender: Any?) {
    pages.dark.toggle()
    UserDefaults.standard.set(pages.dark, forKey: "dark")
  }

  @objc func toggleTwoPages(_ sender: Any?) {
    let spot = currentSpot()
    pages.twoUp.toggle()
    pages.relayout()
    if fitMode != .none { applyFit() }
    go(spot, record: false)
  }

  private var sidebarItem: NSSplitViewItem { split.splitViewItems[0] }

  @objc func toggleSidebarPanel(_ sender: Any?) { setSidebar(shown: sidebarItem.isCollapsed) }

  func setSidebar(shown: Bool) {
    sidebarItem.isCollapsed = !shown
    UserDefaults.standard.set(shown, forKey: "sidebarShown")
    if shown { sidebar.setCurrentPage(currentPage) }
  }

  @objc func showSidebarTab(_ sender: NSMenuItem) {
    sidebar.tab = SidebarController.Tab(rawValue: sender.tag) ?? .contents
    setSidebar(shown: true)
  }

  @objc func startPresentation(_ sender: Any?) {
    guard let d = pages.doc, presentation == nil else { return }
    let screen = window?.screen ?? NSScreen.main!
    let p = PresentationController(doc: d, start: currentPage, screen: screen)
    p.onExit = { [weak self] i in
      guard let self else { return }
      self.presentation = nil
      self.goToPage(i, record: false)
      self.window?.makeKeyAndOrderFront(nil)
    }
    presentation = p
    p.start()
  }

  // MARK: files

  @objc func openInPreview(_ sender: Any?) {
    NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Preview.app"),
                            configuration: NSWorkspace.OpenConfiguration())
  }

  @objc func revealInFinder(_ sender: Any?) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

  @objc func printDocument(_ sender: Any?) {
    guard let d = pages.doc, let win = window else { return }
    let doc = store.items.isEmpty ? d : (store.annotatedCopy(of: d) ?? d)
    printDoc = doc // the operation runs as a sheet: keep the document alive
    guard let op = doc.printOperation(for: NSPrintInfo.shared, scalingMode: .pageScaleToFit, autoRotate: true) else { return }
    op.jobTitle = url.deletingPathExtension().lastPathComponent
    op.runModal(for: win, delegate: nil, didRun: nil, contextInfo: nil)
  }

  @objc func exportWithHighlights(_ sender: Any?) {
    guard let d = pages.doc, let win = window, let copy = store.annotatedCopy(of: d) else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.pdf]
    panel.directoryURL = url.deletingLastPathComponent()
    panel.nameFieldStringValue = url.deletingPathExtension().lastPathComponent + "-highlighted.pdf"
    panel.message = "A copy of the PDF with your highlights as real PDF annotations (they show in Preview, Acrobat…)."
    panel.beginSheetModal(for: win) { r in
      if r == .OK, let out = panel.url { copy.write(to: out) }
    }
  }

  // MARK: window

  func windowDidChangeBackingProperties(_ notification: Notification) { pages.needsDisplay = true }

  @objc func scrollerStyleChanged(_ n: Notification) {
    scroll.scrollerStyle = NSScroller.preferredScrollerStyle
    if fitMode != .none { applyFit() }
  }

  func windowWillClose(_ notification: Notification) {
    fadeTimer?.invalidate()
    saveState()
    presentation?.finish()
    (NSApp.delegate as? AppDelegate)?.windowWillClose(path: url.path)
  }

  // MARK: navigation

  var currentPage: Int {
    let mid = scroll.contentView.bounds.midY
    return pages.frames.firstIndex { $0.maxY + pages.gap / 2 >= mid } ?? max(0, pages.frames.count - 1)
  }

  private func currentSpot() -> Spot {
    let top = scroll.contentView.bounds.minY
    let i = pages.frames.firstIndex { $0.maxY + pages.gap / 2 >= top } ?? 0
    guard i < pages.frames.count else { return Spot(page: 0, frac: 0) }
    let f = pages.frames[i]
    return Spot(page: i, frac: (top - f.minY) / max(f.height, 1))
  }

  private func go(_ s: Spot, record: Bool) {
    guard s.page >= 0, s.page < pages.frames.count else { return }
    let f = pages.frames[s.page]
    if record { pushHistory() }
    scrollToY(f.minY + s.frac * f.height)
  }

  private func pushHistory() {
    back.append(currentSpot())
    if back.count > 100 { back.removeFirst() }
    forward.removeAll()
  }

  @objc func goBack(_ sender: Any?) {
    guard let s = back.popLast() else { NSSound.beep(); return }
    forward.append(currentSpot())
    go(s, record: false)
  }

  @objc func goForward(_ sender: Any?) {
    guard let s = forward.popLast() else { NSSound.beep(); return }
    back.append(currentSpot())
    go(s, record: false)
  }

  func goToPage(_ i: Int, record: Bool = true) {
    guard !pages.frames.isEmpty else { return }
    let i = max(0, min(pages.frames.count - 1, i))
    if record { pushHistory() }
    scrollToY(pages.frames[i].minY - pages.gap / 2)
  }

  /// Scroll so that `y` is at the top, remembering where we were (for ⌘[).
  private func jump(toY y: CGFloat) { pushHistory(); scrollToY(y) }

  @objc func nextPage(_ sender: Any?) { goToPage(currentPage + (pages.twoUp ? 2 : 1), record: false) }
  @objc func previousPage(_ sender: Any?) {
    // if the current page's top is above the window, go to its top first
    let i = currentPage
    let top = pages.frames.indices.contains(i) ? pages.frames[i].minY - pages.gap / 2 : 0
    if scroll.contentView.bounds.minY > top + 4 { scrollToY(top) } else { goToPage(i - (pages.twoUp ? 2 : 1), record: false) }
  }
  @objc func firstPage(_ sender: Any?) { jump(toY: 0) }
  @objc func lastPage(_ sender: Any?) { jump(toY: pages.frame.height) }

  @objc func goToPageDialog(_ sender: Any?) {
    guard let win = window, let n = pages.doc?.pageCount else { return }
    let a = NSAlert()
    a.messageText = "Go to Page"
    a.informativeText = "Page number (1–\(n)):"
    let tf = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
    tf.placeholderString = "\(currentPage + 1)"
    a.accessoryView = tf
    a.addButton(withTitle: "Go")
    a.addButton(withTitle: "Cancel")
    a.window.initialFirstResponder = tf
    a.beginSheetModal(for: win) { [weak self] r in
      if r == .alertFirstButtonReturn, let p = Int(tf.stringValue.trimmingCharacters(in: .whitespaces)) {
        self?.goToPage(p - 1)
      }
    }
  }

  private func scrollBy(_ dy: CGFloat) {
    let clip = scroll.contentView
    var r = clip.bounds
    r.origin.y += dy
    clip.setBoundsOrigin(clip.constrainBoundsRect(r).origin)
    scroll.reflectScrolledClipView(clip)
  }

  private func scrollToY(_ y: CGFloat) {
    let clip = scroll.contentView
    var r = clip.bounds
    r.origin.y = y
    clip.setBoundsOrigin(clip.constrainBoundsRect(r).origin)
    scroll.reflectScrolledClipView(clip)
  }

  /// Bring `r` (view coordinates) into view if it is not visible already.
  private func reveal(_ r: NSRect, record: Bool) {
    let clip = scroll.contentView
    let vis = clip.documentVisibleRect
    if record { pushHistory() }
    if !vis.contains(r) {
      var b = clip.bounds
      b.origin.y = r.midY - vis.height * 0.4
      if r.minX < vis.minX || r.maxX > vis.maxX { b.origin.x = r.midX - vis.width / 2 }
      clip.setBoundsOrigin(clip.constrainBoundsRect(b).origin)
      scroll.reflectScrolledClipView(clip)
    }
  }

  func handleKey(_ e: NSEvent) -> Bool {
    let ch = e.charactersIgnoringModifiers ?? ""
    let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
    let pageH = scroll.contentView.bounds.height * 0.9
    if flags.contains(.control) {
      switch ch {
      case "o": goBack(nil)
      case "i": goForward(nil)
      case "f": scrollBy(pageH)
      case "b": scrollBy(-pageH)
      case "d": scrollBy(pageH / 2)
      case "u": scrollBy(-pageH / 2)
      default: return false
      }
      return true
    }
    if flags.contains(.command) { return false }
    if e.keyCode == 53 { // Esc: drop the selection, then the search marks
      count = ""
      if pages.selection != nil { pages.selection = nil } else if !matches.isEmpty { clearSearch() }
      return true
    }
    if let c = ch.first, c.isNumber, ch.count == 1, !(c == "0" && count.isEmpty) {
      count.append(c)
      return true
    }
    let n = Int(count)
    count = ""
    let rep = CGFloat(n ?? 1)
    switch ch {
    case "j": scrollBy(60 * rep)
    case "k": scrollBy(-60 * rep)
    case " ": scrollBy(flags.contains(.shift) ? -pageH : pageH)
    case "d": scrollBy(pageH)
    case "u": scrollBy(-pageH)
    case "J", "L": goToPage(currentPage + Int(rep) * (pages.twoUp ? 2 : 1), record: false)
    case "K", "H": goToPage(currentPage - Int(rep) * (pages.twoUp ? 2 : 1), record: false)
    case "g": if let n { goToPage(n - 1) } else { firstPage(nil) }
    case "G": if let n { goToPage(n - 1) } else { lastPage(nil) }
    case "+", "=": zoom(1.2)
    case "-", "_": zoom(1 / 1.2)
    case "0", "w": setFit(.width)
    case "f": setFit(.page)
    case "/": showFind(nil)
    case "n": findNext(nil)
    case "N": findPrevious(nil)
    case "h": highlightSelection(with: highlightColor)
    case "y": copy(nil)
    case "i": toggleDark(nil)
    case "s": toggleSidebarPanel(nil)
    case "t": toggleTwoPages(nil)
    case "p": startPresentation(nil)
    case "?": (NSApp.delegate as? AppDelegate)?.showShortcuts(nil)
    default:
      switch e.keyCode {
      case 125: scrollBy(60)            // down
      case 126: scrollBy(-60)           // up
      case 124: nextPage(nil)           // right
      case 123: previousPage(nil)       // left
      case 121: scrollBy(pageH)         // page down
      case 116: scrollBy(-pageH)        // page up
      case 115: firstPage(nil)          // home
      case 119: lastPage(nil)           // end
      default: return false
      }
    }
    return true
  }

  func updateStatus() {
    guard let d = pages.doc else { return }
    let i = currentPage
    var sub = "Page \(i + 1) of \(d.pageCount)"
    if !query.isEmpty {
      sub += matches.isEmpty ? "  ·  no matches" : "  ·  match \(matchIndex + 1) of \(matches.count)"
    }
    if window?.subtitle != sub { window?.subtitle = sub }
    if i != lastPage {
      if lastPage >= 0 { content.flashBadge("\(i + 1) / \(d.pageCount)") }
      lastPage = i
      sidebar.setCurrentPage(i)
    }
  }

  // MARK: search

  @objc func showFind(_ sender: Any?) {
    guard let item = searchItem else { return }
    if let s = pages.selection?.string, query.isEmpty, !s.isEmpty, s.count < 80, !s.contains("\n") {
      searchField?.stringValue = s
      find(s, jump: true)
    }
    item.beginSearchInteraction()
  }

  @objc func useSelectionForFind(_ sender: Any?) {
    guard let s = pages.selection?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { NSSound.beep(); return }
    let q = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    searchField?.stringValue = q
    find(q, jump: true)
  }

  /// Find every occurrence of `q`; the current match becomes the first one at or after the top of
  /// the window (or stays the same one after a recompile).
  func find(_ q: String, jump: Bool) {
    guard let d = pages.doc else { return }
    let q = q.trimmingCharacters(in: .whitespacesAndNewlines)
    let sameQuery = q == query
    query = q
    guard !q.isEmpty else { clearSearch(); return }
    let sels = d.findString(q, withOptions: [.caseInsensitive, .diacriticInsensitive])
    matches = sels.compactMap { s in
      guard let p = s.pages.first else { return nil }
      let rects = lineRects(s, page: p)
      return rects.isEmpty ? nil : (d.index(for: p), rects)
    }
    var grouped: [Int: [CGRect]] = [:]
    for m in matches { grouped[m.page, default: []] += m.rects }
    pages.matchRects = grouped
    if matches.isEmpty {
      matchIndex = -1
    } else if sameQuery && !jump && matchIndex >= 0 {
      matchIndex = min(matchIndex, matches.count - 1)
    } else {
      let top = scroll.contentView.bounds.minY
      matchIndex = matches.firstIndex { m in
        pages.viewRect(m.rects[0], page: m.page).minY >= top
      } ?? 0
    }
    showMatch(scroll: jump)
  }

  private func showMatch(scroll: Bool) {
    guard matchIndex >= 0, matchIndex < matches.count else {
      pages.currentMatch = nil
      updateStatus()
      return
    }
    let m = matches[matchIndex]
    pages.currentMatch = m
    if scroll {
      let r = m.rects.map { pages.viewRect($0, page: m.page) }.reduce(NSRect.null) { $0.union($1) }
      reveal(r.insetBy(dx: -20, dy: -20), record: false)
    }
    updateStatus()
  }

  @objc func findNext(_ sender: Any?) { stepMatch(1) }
  @objc func findPrevious(_ sender: Any?) { stepMatch(-1) }

  private func stepMatch(_ d: Int) {
    if let w = searchWork, !w.isCancelled { w.perform(); w.cancel() } // typed but not searched yet
    guard !matches.isEmpty else { NSSound.beep(); return }
    matchIndex = (matchIndex + d + matches.count) % matches.count
    showMatch(scroll: true)
  }

  func clearSearch() {
    query = ""
    matches = []
    matchIndex = -1
    pages.matchRects = [:]
    pages.currentMatch = nil
    updateStatus()
  }

  func controlTextDidChange(_ obj: Notification) {
    guard let field = obj.object as? NSSearchField else { return }
    searchWork?.cancel()
    let q = field.stringValue
    let w = DispatchWorkItem { [weak self] in self?.find(q, jump: true) }
    searchWork = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
  }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
    if sel == #selector(NSResponder.insertNewline(_:)) {
      let pending = searchWork.map { !$0.isCancelled } ?? false
      if pending { searchWork?.perform(); searchWork?.cancel() }
      else if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { findPrevious(nil) } else { findNext(nil) }
      return true
    }
    if sel == #selector(NSResponder.cancelOperation(_:)) {
      searchWork?.cancel()
      searchField?.stringValue = ""
      clearSearch()
      window?.makeFirstResponder(pages)
      return true
    }
    return false
  }

  func searchFieldDidEndSearching(_ sender: NSSearchField) {
    searchWork?.cancel()
    clearSearch()
  }

  // MARK: selection & copy

  @objc func copy(_ sender: Any?) {
    guard let s = pages.selection else { NSSound.beep(); return }
    let text = reflowedText(s)
    guard !text.isEmpty else { NSSound.beep(); return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  }

  /// Copy exactly as laid out in the PDF, one line per line.
  @objc func copyRaw(_ sender: Any?) {
    guard let s = pages.selection?.string, !s.isEmpty else { NSSound.beep(); return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
  }

  @objc override func selectAll(_ sender: Any?) {
    window?.makeFirstResponder(pages)
    pages.selection = pages.doc?.selectionForEntireDocument
  }

  @objc func copyPageImage(_ sender: NSMenuItem) {
    let i = (sender.representedObject as? Int) ?? currentPage
    guard let img = pages.pageImage(i) else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.writeObjects([img])
  }

  @objc func lookUpSelection(_ sender: Any?) {
    guard let s = pages.selection, let str = s.string?.trimmingCharacters(in: .whitespacesAndNewlines), !str.isEmpty,
          let first = pages.selectionRects.sorted(by: { $0.key < $1.key }).first, let r = first.value.first else { return }
    let v = pages.viewRect(r, page: first.key)
    pages.showDefinition(for: NSAttributedString(string: str, attributes: [.font: NSFont.systemFont(ofSize: 13)]),
                         at: NSPoint(x: v.minX, y: v.maxY))
  }

  @objc func jumpToSource(_ sender: NSMenuItem) {
    if let v = sender.representedObject as? NSValue { inverseSearch(at: v.pointValue) }
  }

  // MARK: highlights

  func refreshHighlights() {
    pages.highlights = store.items
    sidebar.setHighlights(store.items)
  }

  func highlightSelection(with color: HighlightColor) {
    guard let sel = pages.selection, let d = pages.doc else { NSSound.beep(); return }
    let lines = sel.selectionsByLine()
    var added: [Highlight] = []
    for p in sel.pages {
      let ls = lines.filter { $0.pages.first == p }
      guard !ls.isEmpty, let s = PDFSelection(document: d) as PDFSelection? else { continue }
      s.add(ls)
      let rects = lineRects(s, page: p)
      let text = reflowedText(s)
      guard !rects.isEmpty, !text.isEmpty else { continue }
      let raw = ls.compactMap { $0.string?.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: " ")
      added.append(Highlight(text: text, raw: raw, page: d.index(for: p), rects: rects, color: color))
    }
    guard !added.isEmpty else { NSSound.beep(); return }
    highlightColor = color
    pages.selection = nil
    addHighlights(added, actionName: "Highlight")
  }

  @objc func highlightMenu(_ sender: NSMenuItem) {
    guard let raw = sender.representedObject as? String, let c = HighlightColor(rawValue: raw) else { return }
    highlightSelection(with: c)
  }

  @objc func highlightToolbar(_ sender: Any?) { highlightSelection(with: highlightColor) }

  private func addHighlights(_ hs: [Highlight], actionName: String) {
    for h in hs { store.add(h) }
    window?.undoManager?.registerUndo(withTarget: self) { $0.removeHighlights(hs, actionName: actionName) }
    window?.undoManager?.setActionName(actionName)
    refreshHighlights()
  }

  private func removeHighlights(_ hs: [Highlight], actionName: String) {
    for h in hs { store.remove(id: h.id) }
    window?.undoManager?.registerUndo(withTarget: self) { $0.addHighlights(hs, actionName: actionName) }
    window?.undoManager?.setActionName(actionName)
    refreshHighlights()
  }

  @objc func removeHighlightMenu(_ sender: NSMenuItem) {
    guard let id = sender.representedObject as? UUID, let h = store.items.first(where: { $0.id == id }) else { return }
    removeHighlights([h], actionName: "Remove Highlight")
  }

  @objc func recolorHighlight(_ sender: NSMenuItem) {
    guard let pair = sender.representedObject as? [String], pair.count == 2, let id = UUID(uuidString: pair[0]),
          let c = HighlightColor(rawValue: pair[1]) else { return }
    store.recolor(id: id, c)
    highlightColor = c
    refreshHighlights()
  }

  @objc func copyHighlightText(_ sender: NSMenuItem) {
    guard let id = sender.representedObject as? UUID, let h = store.items.first(where: { $0.id == id }) else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(h.text, forType: .string)
  }

  @objc func removeAllHighlights(_ sender: Any?) {
    guard !store.items.isEmpty, let win = window else { return }
    let a = NSAlert()
    a.messageText = "Remove all \(store.items.count) highlights?"
    a.informativeText = "You can undo this with ⌘Z."
    a.addButton(withTitle: "Remove All")
    a.addButton(withTitle: "Cancel")
    a.beginSheetModal(for: win) { [weak self] r in
      guard let self, r == .alertFirstButtonReturn else { return }
      self.removeHighlights(self.store.items, actionName: "Remove All Highlights")
    }
  }

  @objc func copyAllHighlights(_ sender: Any?) { sidebarCopyHighlights() }

  @objc func showHighlightsList(_ sender: Any?) {
    sidebar.tab = .highlights
    setSidebar(shown: true)
  }

  // MARK: sidebar delegate

  func sidebarGo(toPage index: Int) { goToPage(index) }

  func sidebarGo(to destination: PDFDestination) { go(to: destination) }

  func sidebarShowHighlight(_ id: UUID) {
    guard let h = store.items.first(where: { $0.id == id }), h.page < pages.frames.count else { return }
    let r = h.rects.map { pages.viewRect($0, page: h.page) }.reduce(NSRect.null) { $0.union($1) }
    reveal(r.insetBy(dx: -10, dy: -10), record: true)
    flash(page: h.page, rect: r.insetBy(dx: -3, dy: -3))
  }

  func sidebarRemoveHighlight(_ id: UUID) {
    guard let h = store.items.first(where: { $0.id == id }) else { return }
    removeHighlights([h], actionName: "Remove Highlight")
  }

  func sidebarCopyHighlights() {
    let text = store.items.map { "• \($0.text) (p. \($0.page + 1))" }.joined(separator: "\n")
    guard !text.isEmpty else { NSSound.beep(); return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  }

  // MARK: context menu

  func contextMenu(at p: NSPoint) -> NSMenu {
    let m = NSMenu()
    m.autoenablesItems = false
    @discardableResult func add(_ title: String, _ action: Selector, _ obj: Any? = nil, key: String = "") -> NSMenuItem {
      let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
      it.target = self
      it.representedObject = obj
      m.addItem(it)
      return it
    }
    if let sel = pages.selection, let str = sel.string, !str.isEmpty {
      add("Copy", #selector(copy(_:)))
      add("Copy with Line Breaks", #selector(copyRaw(_:)))
      let hl = NSMenuItem(title: "Highlight", action: nil, keyEquivalent: "")
      let sub = NSMenu()
      for c in HighlightColor.allCases {
        let it = NSMenuItem(title: c.title, action: #selector(highlightMenu(_:)), keyEquivalent: "")
        it.target = self
        it.representedObject = c.rawValue
        it.image = c.swatch
        if c == highlightColor { it.title += "  (H)" }
        sub.addItem(it)
      }
      hl.submenu = sub
      m.addItem(hl)
      m.addItem(.separator())
      let word = str.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
      let short = word.count > 24 ? String(word.prefix(24)) + "…" : word
      add("Look Up “\(short)”", #selector(lookUpSelection(_:)))
      add("Find “\(short)”", #selector(useSelectionForFind(_:)))
      m.addItem(.separator())
    } else if let id = pages.highlightID(at: p), let h = store.items.first(where: { $0.id == id }) {
      add("Copy Highlighted Text", #selector(copyHighlightText(_:)), id)
      let col = NSMenuItem(title: "Colour", action: nil, keyEquivalent: "")
      let sub = NSMenu()
      for c in HighlightColor.allCases {
        let it = NSMenuItem(title: c.title, action: #selector(recolorHighlight(_:)), keyEquivalent: "")
        it.target = self
        it.representedObject = [id.uuidString, c.rawValue]
        it.image = c.swatch
        it.state = c == h.color ? .on : .off
        sub.addItem(it)
      }
      col.submenu = sub
      m.addItem(col)
      add("Remove Highlight", #selector(removeHighlightMenu(_:)), id)
      m.addItem(.separator())
    }
    if pages.pageIndex(at: p) != nil {
      add("Jump to Source", #selector(jumpToSource(_:)), NSValue(point: p))
    }
    if let i = pages.pageIndex(at: p) {
      add("Copy Page \(i + 1) as Image", #selector(copyPageImage(_:)), i)
    }
    m.addItem(.separator())
    add("Select All", #selector(selectAll(_:)))
    add(pages.dark ? "Light Pages" : "Dark Pages", #selector(toggleDark(_:)))
    add(sidebarItem.isCollapsed ? "Show Sidebar" : "Hide Sidebar", #selector(toggleSidebarPanel(_:)))
    return m
  }

  // MARK: menu validation

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    guard let a = item.action else { return true }
    let hasSel = pages.selection != nil
    switch a {
    case #selector(copy(_:)), #selector(copyRaw(_:)), #selector(highlightMenu(_:)), #selector(lookUpSelection(_:)),
         #selector(useSelectionForFind(_:)), #selector(highlightToolbar(_:)):
      return hasSel
    case #selector(toggleSidebarPanel(_:)):
      item.title = sidebarItem.isCollapsed ? "Show Sidebar" : "Hide Sidebar"
    case #selector(toggleDark(_:)): item.state = pages.dark ? .on : .off
    case #selector(toggleTwoPages(_:)): item.state = pages.twoUp ? .on : .off
    case #selector(zoomFit(_:)): item.state = fitMode == .width ? .on : .off
    case #selector(zoomFitPage(_:)): item.state = fitMode == .page ? .on : .off
    case #selector(goBack(_:)): return !back.isEmpty
    case #selector(goForward(_:)): return !forward.isEmpty
    case #selector(findNext(_:)), #selector(findPrevious(_:)): return !matches.isEmpty
    case #selector(exportWithHighlights(_:)), #selector(removeAllHighlights(_:)), #selector(copyAllHighlights(_:)):
      return !store.items.isEmpty
    case #selector(showSidebarTab(_:)):
      item.state = !sidebarItem.isCollapsed && sidebar.tab.rawValue == item.tag ? .on : .off
    default: break
    }
    return true
  }

  // MARK: toolbar

  private enum TB {
    static let sidebar = NSToolbarItem.Identifier("sidebar")
    static let zoom = NSToolbarItem.Identifier("zoom")
    static let highlight = NSToolbarItem.Identifier("highlight")
    static let dark = NSToolbarItem.Identifier("dark")
    static let search = NSToolbarItem.Identifier("search")
    static let present = NSToolbarItem.Identifier("present")
    static let source = NSToolbarItem.Identifier("source")
  }

  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    [TB.sidebar, .flexibleSpace, TB.zoom, TB.highlight, TB.dark, TB.search]
  }

  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    [TB.sidebar, TB.zoom, TB.highlight, TB.dark, TB.search, TB.present, TB.source, .flexibleSpace, .space]
  }

  func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
               willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
    func symbol(_ name: String, _ label: String) -> NSImage? {
      NSImage(systemSymbolName: name, accessibilityDescription: label)
    }
    func button(_ symbolName: String, _ label: String, _ tip: String, _ action: Selector) -> NSToolbarItem {
      let it = NSToolbarItem(itemIdentifier: id)
      it.image = symbol(symbolName, label)
      it.label = label
      it.paletteLabel = label
      it.toolTip = tip
      it.target = self
      it.action = action
      it.isBordered = true
      return it
    }
    switch id {
    case TB.sidebar:
      return button("sidebar.left", "Sidebar", "Contents, pages and highlights (S, ⌃⌘S)", #selector(toggleSidebarPanel(_:)))
    case TB.zoom:
      let g = NSToolbarItemGroup(itemIdentifier: id,
                                 images: [symbol("minus.magnifyingglass", "Zoom Out")!, symbol("plus.magnifyingglass", "Zoom In")!],
                                 selectionMode: .momentary, labels: ["Zoom Out", "Zoom In"],
                                 target: self, action: #selector(zoomGroup(_:)))
      g.label = "Zoom"
      g.paletteLabel = "Zoom"
      g.toolTip = "Zoom out / in (⌘- / ⌘=; ⌘0 fits the width)"
      return g
    case TB.highlight:
      let it = NSMenuToolbarItem(itemIdentifier: id)
      it.image = symbol("highlighter", "Highlight")
      it.label = "Highlight"
      it.paletteLabel = "Highlight"
      it.toolTip = "Highlight the selected text (H). The arrow picks the colour."
      it.target = self
      it.action = #selector(highlightToolbar(_:))
      let menu = NSMenu()
      for c in HighlightColor.allCases {
        let mi = NSMenuItem(title: c.title, action: #selector(highlightMenu(_:)), keyEquivalent: "")
        mi.target = self
        mi.representedObject = c.rawValue
        mi.image = c.swatch
        menu.addItem(mi)
      }
      menu.addItem(.separator())
      let list = NSMenuItem(title: "Show Highlights", action: #selector(showHighlightsList(_:)), keyEquivalent: "")
      list.target = self
      menu.addItem(list)
      it.menu = menu
      return it
    case TB.dark:
      return button("circle.lefthalf.filled", "Dark Pages", "Dark pages (I)", #selector(toggleDark(_:)))
    case TB.present:
      return button("play.rectangle", "Present", "Present full screen, one page at a time (P)", #selector(startPresentation(_:)))
    case TB.source:
      return button("doc.text.magnifyingglass", "Preview", "Open in Preview (⌘O)", #selector(openInPreview(_:)))
    case TB.search:
      let it = NSSearchToolbarItem(itemIdentifier: id)
      it.label = "Search"
      it.paletteLabel = "Search"
      it.preferredWidthForSearchField = 220
      it.searchField.placeholderString = "Search"
      it.searchField.delegate = self
      it.searchField.sendsSearchStringImmediately = false
      it.searchField.sendsWholeSearchString = true
      it.searchField.target = nil
      it.searchField.action = nil
      searchItem = it
      return it
    default:
      return nil
    }
  }

  // MARK: SyncTeX flash

  func flash(page: Int, rect: NSRect) {
    fadeTimer?.invalidate()
    // the previous highlight (possibly mid-fade) must be repainted away, not left on the page
    if let old = pages.highlight { pages.setNeedsDisplay(old.rect.insetBy(dx: -4, dy: -4)) }
    pages.highlight = (page, rect)
    pages.highlightAlpha = 1
    pages.setNeedsDisplay(rect.insetBy(dx: -4, dy: -4))
    let start = Date()
    let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] t in
      guard let self else { t.invalidate(); return }
      let el = Date().timeIntervalSince(start)
      self.pages.highlightAlpha = el < 0.9 ? 1 : max(0, 1 - CGFloat((el - 0.9) / 0.6))
      self.pages.setNeedsDisplay(rect.insetBy(dx: -4, dy: -4))
      if self.pages.highlightAlpha <= 0 {
        t.invalidate()
        if self.fadeTimer === t { self.pages.highlight = nil }
      }
    }
    RunLoop.main.add(timer, forMode: .common)  // keeps fading while you scroll
    fadeTimer = timer
  }

  // MARK: SyncTeX

  /// Show `line` of `tex`. Scrolls only if it is off-screen (or `force`); optionally highlights it.
  func forwardSearch(line: Int, tex: String, highlight: Bool, force: Bool) {
    let pdf = url.path
    DispatchQueue.global(qos: .userInitiated).async {
      let boxes = synctexView(pdf: pdf, line: line, tex: tex)
      DispatchQueue.main.async { [weak self] in
        guard let self, let first = boxes.first, first.page >= 1, first.page <= self.pages.frames.count else { return }
        let f = self.pages.frames[first.page - 1]
        var r = NSRect.null
        for b in boxes where b.page == first.page && abs(b.v - first.v) < 40 {
          let ht = max(b.ht, 9)
          r = r.union(NSRect(x: f.minX + b.h - 3, y: f.minY + b.v - ht - 2, width: max(b.w, 24) + 6, height: ht + 6))
        }
        if r.isNull { return }
        let vis = self.scroll.contentView.documentVisibleRect
        dlog("forward line=\(line) boxes=\(boxes.count) page=\(first.page) r=\(r) vis=\(vis) force=\(force)")
        if force || !vis.contains(r) {
          self.scrollToY(r.midY - vis.height * 0.35)
        }
        if highlight { self.flash(page: first.page - 1, rect: r) }
      }
    }
  }

  func inverseSearch(at p: NSPoint) {
    guard let block = pages.contentBlock(at: p) else { dlog("inverse: no content at \(p)"); return }
    let i = block.page
    let f = pages.frames[i]
    dlog("inverse: content block page=\(i + 1) rect=(\(Int(block.rect.minX - f.minX)), \(Int(block.rect.minY - f.minY)), \(Int(block.rect.width)), \(Int(block.rect.height)))")
    flash(page: i, rect: block.rect)
    let pdf = url.path, nvim = self.nvim, appname = self.appname, editor = self.editorPID
    let x = p.x - f.minX, y = p.y - f.minY
    DispatchQueue.global(qos: .userInitiated).async {
      guard let hit = synctexEdit(pdf: pdf, page: i + 1, x: x, y: y) else { dlog("inverse: no synctex hit"); return }
      dlog("inverse: page=\(i + 1) x=\(x) y=\(y) -> \(hit.file):\(hit.line) nvim=\(nvim) appname=\(appname)")
      let escaped = hit.file.replacingOccurrences(of: "'", with: "''")
      runProcess(nvim, ["--headless", "-c", "VimtexInverseSearch \(hit.line) '\(escaped)'", "-c", "qa!"],
                 env: ["NVIM_APPNAME": appname], timeout: 10)
      // Like Overleaf: after the jump, the cursor is in the editor, ready to type.
      if editor > 0 {
        DispatchQueue.main.async { NSRunningApplication(processIdentifier: editor)?.activate() }
      }
    }
  }

  // MARK: links

  func followLink(at p: NSPoint) {
    guard let ann = pages.link(at: p) else { return }
    if let u = ann.url ?? (ann.action as? PDFActionURL)?.url {
      NSWorkspace.shared.open(u)
      return
    }
    if let dest = ann.destination ?? (ann.action as? PDFActionGoTo)?.destination { go(to: dest) }
  }

  func go(to dest: PDFDestination) {
    guard let d = pages.doc, let dp = dest.page else { return }
    let di = d.index(for: dp)
    guard di >= 0, di < pages.frames.count else { return }
    let df = pages.frames[di]
    let crop = dp.bounds(for: .cropBox)
    var y = df.minY - pages.gap / 2
    if dest.point.y != kPDFDestinationUnspecifiedValue, dest.point.y < crop.maxY - 1 {
      y = df.minY + (crop.maxY - dest.point.y) - 20
    }
    jump(toY: y)
  }
}
