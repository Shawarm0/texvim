// Sidebar: table of contents (the PDF's bookmarks, i.e. your \section headings via hyperref),
// page thumbnails, and the list of highlights.

import Cocoa
import PDFKit

protocol SidebarDelegate: AnyObject {
  func sidebarGo(toPage index: Int)
  func sidebarGo(to destination: PDFDestination)
  func sidebarShowHighlight(_ id: UUID)
  func sidebarRemoveHighlight(_ id: UUID)
  func sidebarCopyHighlights()
}

final class SidebarController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate,
  NSTableViewDataSource, NSTableViewDelegate {
  enum Tab: Int { case contents, pages, highlights }

  weak var delegate: SidebarDelegate?
  private(set) var doc: PDFDocument?
  private var highlights: [Highlight] = []
  private var thumbs: [Int: NSImage] = [:]
  private var programmatic = false

  private let tabs = NSSegmentedControl(labels: ["Contents", "Pages", "Highlights"], trackingMode: .selectOne,
                                        target: nil, action: nil)
  private let outline = NSOutlineView()
  private let pagesTable = NSTableView()
  private let hlTable = NSTableView()
  private let outlineScroll = NSScrollView(), pagesScroll = NSScrollView(), hlScroll = NSScrollView()
  private let emptyLabel = NSTextField(wrappingLabelWithString: "")
  private let copyButton = NSButton(title: "Copy All", target: nil, action: nil)

  var tab: Tab {
    get { Tab(rawValue: tabs.selectedSegment) ?? .contents }
    set { tabs.selectedSegment = newValue.rawValue; showTab() }
  }

  override func loadView() {
    let v = NSView()
    tabs.target = self
    tabs.action = #selector(tabChanged)
    tabs.segmentStyle = .automatic
    tabs.controlSize = .small
    tabs.selectedSegment = UserDefaults.standard.integer(forKey: "sidebarTab")
    tabs.translatesAutoresizingMaskIntoConstraints = false
    v.addSubview(tabs)

    func setup(_ s: NSScrollView, _ t: NSTableView) {
      t.headerView = nil
      t.style = .sourceList
      t.backgroundColor = .clear
      t.intercellSpacing = NSSize(width: 0, height: 2)
      let col = NSTableColumn(identifier: .init("c"))
      col.resizingMask = .autoresizingMask
      t.addTableColumn(col)
      if let o = t as? NSOutlineView { o.outlineTableColumn = col; o.indentationPerLevel = 12 }
      t.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
      t.dataSource = self
      t.delegate = self
      t.target = self
      t.action = #selector(rowClicked(_:))
      s.documentView = t
      s.hasVerticalScroller = true
      s.drawsBackground = false
      s.autohidesScrollers = true
      s.translatesAutoresizingMaskIntoConstraints = false
      v.addSubview(s)
      NSLayoutConstraint.activate([
        s.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: 8),
        s.leadingAnchor.constraint(equalTo: v.leadingAnchor),
        s.trailingAnchor.constraint(equalTo: v.trailingAnchor),
        s.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: t === hlTable ? -36 : 0),
      ])
    }
    setup(outlineScroll, outline)
    setup(pagesScroll, pagesTable)
    setup(hlScroll, hlTable)
    pagesTable.style = .plain
    pagesTable.selectionHighlightStyle = .regular

    let menu = NSMenu()
    menu.addItem(withTitle: "Go to Highlight", action: #selector(menuGo(_:)), keyEquivalent: "").target = self
    menu.addItem(withTitle: "Copy Text", action: #selector(menuCopy(_:)), keyEquivalent: "").target = self
    menu.addItem(.separator())
    menu.addItem(withTitle: "Remove Highlight", action: #selector(menuRemove(_:)), keyEquivalent: "").target = self
    hlTable.menu = menu

    copyButton.target = self
    copyButton.action = #selector(copyAll)
    copyButton.bezelStyle = .rounded
    copyButton.controlSize = .small
    copyButton.toolTip = "Copy every highlight (with page numbers) as a list"
    copyButton.translatesAutoresizingMaskIntoConstraints = false
    v.addSubview(copyButton)

    emptyLabel.textColor = .secondaryLabelColor
    emptyLabel.font = .systemFont(ofSize: 12)
    emptyLabel.alignment = .center
    emptyLabel.translatesAutoresizingMaskIntoConstraints = false
    v.addSubview(emptyLabel)

    NSLayoutConstraint.activate([
      tabs.topAnchor.constraint(equalTo: v.topAnchor, constant: 8),
      tabs.centerXAnchor.constraint(equalTo: v.centerXAnchor),
      tabs.leadingAnchor.constraint(greaterThanOrEqualTo: v.leadingAnchor, constant: 8),
      copyButton.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -8),
      copyButton.centerXAnchor.constraint(equalTo: v.centerXAnchor),
      emptyLabel.centerYAnchor.constraint(equalTo: v.centerYAnchor),
      emptyLabel.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 16),
      emptyLabel.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -16),
    ])
    view = v
    showTab()
  }

  @objc private func tabChanged() {
    UserDefaults.standard.set(tabs.selectedSegment, forKey: "sidebarTab")
    showTab()
  }

  private func showTab() {
    guard isViewLoaded else { return }
    outlineScroll.isHidden = tab != .contents
    pagesScroll.isHidden = tab != .pages
    hlScroll.isHidden = tab != .highlights
    copyButton.isHidden = tab != .highlights || highlights.isEmpty
    switch tab {
    case .contents:
      emptyLabel.stringValue = "No table of contents.\n\nIt comes from the PDF's bookmarks: add \\usepackage{hyperref} to get one."
      emptyLabel.isHidden = (doc?.outlineRoot?.numberOfChildren ?? 0) > 0
    case .pages:
      emptyLabel.isHidden = true
    case .highlights:
      emptyLabel.stringValue = "No highlights yet.\n\nSelect text, then press H (or right-click → Highlight)."
      emptyLabel.isHidden = !highlights.isEmpty
    }
  }

  // MARK: data

  func setDocument(_ d: PDFDocument?) {
    doc = d
    thumbs.removeAll()
    guard isViewLoaded else { return }
    let expanded = expandedTitles()
    outline.reloadData()
    if let root = d?.outlineRoot {
      // keep previously expanded sections open; top level open by default
      for i in 0..<root.numberOfChildren {
        if let c = root.child(at: i) { restoreExpansion(c, expanded: expanded, level: 0) }
      }
    }
    pagesTable.reloadData()
    showTab()
  }

  private func expandedTitles() -> Set<String> {
    var s = Set<String>()
    for r in 0..<outline.numberOfRows {
      if let o = outline.item(atRow: r) as? PDFOutline, outline.isItemExpanded(o) { s.insert(o.label ?? "") }
    }
    return s
  }

  private func restoreExpansion(_ o: PDFOutline, expanded: Set<String>, level: Int) {
    guard o.numberOfChildren > 0 else { return }
    if expanded.isEmpty ? level == 0 : expanded.contains(o.label ?? "") {
      outline.expandItem(o)
      for i in 0..<o.numberOfChildren { if let c = o.child(at: i) { restoreExpansion(c, expanded: expanded, level: level + 1) } }
    }
  }

  func setHighlights(_ h: [Highlight]) {
    highlights = h
    guard isViewLoaded else { return }
    hlTable.reloadData()
    showTab()
  }

  func setCurrentPage(_ i: Int) {
    guard isViewLoaded, i >= 0, i < pagesTable.numberOfRows, pagesTable.selectedRow != i else { return }
    programmatic = true
    pagesTable.selectRowIndexes([i], byExtendingSelection: false)
    if !pagesScroll.isHidden { pagesTable.scrollRowToVisible(i) }
    programmatic = false
  }

  // MARK: outline view

  func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
    ((item as? PDFOutline) ?? doc?.outlineRoot)?.numberOfChildren ?? 0
  }

  func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
    ((item as? PDFOutline) ?? doc?.outlineRoot)!.child(at: index)!
  }

  func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
    ((item as? PDFOutline)?.numberOfChildren ?? 0) > 0
  }

  func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
    guard let o = item as? PDFOutline else { return nil }
    let cell = NSTableCellView()
    let label = NSTextField(labelWithString: o.label ?? "")
    label.lineBreakMode = .byTruncatingTail
    label.font = outline.level(forItem: o) == 0 ? .systemFont(ofSize: 12, weight: .medium) : .systemFont(ofSize: 12)
    let num = NSTextField(labelWithString: o.destination?.page.flatMap { doc?.index(for: $0) }.map { "\($0 + 1)" } ?? "")
    num.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    num.textColor = .secondaryLabelColor
    for f in [label, num] { f.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview(f) }
    label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
      label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
      num.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 6),
      num.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
      num.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
    ])
    cell.toolTip = o.label
    return cell
  }

  // MARK: tables (pages and highlights)

  func numberOfRows(in tableView: NSTableView) -> Int {
    tableView === pagesTable ? (doc?.pageCount ?? 0) : highlights.count
  }

  private var thumbWidth: CGFloat { max(60, (view.bounds.width - 40)) }

  func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
    if tableView === hlTable { return 52 }
    guard let p = doc?.page(at: row) else { return 100 }
    let s = pageSize(p)
    return min(thumbWidth, 150) * s.height / max(s.width, 1) + 24
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    tableView === pagesTable ? thumbCell(row) : highlightCell(row)
  }

  private func thumbCell(_ row: Int) -> NSView? {
    guard let p = doc?.page(at: row) else { return nil }
    let w = min(thumbWidth, 150)
    let s = pageSize(p)
    let size = NSSize(width: w, height: w * s.height / max(s.width, 1))
    if thumbs[row] == nil { thumbs[row] = p.thumbnail(of: NSSize(width: size.width * 2, height: size.height * 2), for: .cropBox) }
    let cell = NSView()
    let iv = NSImageView(image: thumbs[row]!)
    iv.imageScaling = .scaleProportionallyUpOrDown
    iv.wantsLayer = true
    iv.layer?.borderColor = NSColor.separatorColor.cgColor
    iv.layer?.borderWidth = 1
    let num = NSTextField(labelWithString: "\(row + 1)")
    num.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    num.textColor = .secondaryLabelColor
    for v in [iv, num] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview(v) }
    NSLayoutConstraint.activate([
      iv.topAnchor.constraint(equalTo: cell.topAnchor, constant: 4),
      iv.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
      iv.widthAnchor.constraint(equalToConstant: size.width),
      iv.heightAnchor.constraint(equalToConstant: size.height),
      num.topAnchor.constraint(equalTo: iv.bottomAnchor, constant: 2),
      num.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
    ])
    return cell
  }

  private func highlightCell(_ row: Int) -> NSView? {
    guard row < highlights.count else { return nil }
    let h = highlights[row]
    let cell = NSTableCellView()
    let dot = NSImageView(image: h.color.swatch)
    let text = NSTextField(wrappingLabelWithString: h.text.split(whereSeparator: \.isNewline).joined(separator: " "))
    text.maximumNumberOfLines = 2
    text.lineBreakMode = .byWordWrapping
    text.cell?.truncatesLastVisibleLine = true
    text.preferredMaxLayoutWidth = max(80, view.bounds.width - 40)
    text.font = .systemFont(ofSize: 12)
    text.textColor = h.found ? .labelColor : .secondaryLabelColor
    let page = NSTextField(labelWithString: "p. \(h.page + 1)" + (h.found ? "" : " · not found"))
    page.font = .systemFont(ofSize: 10)
    page.textColor = .secondaryLabelColor
    for v in [dot, text, page] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview(v) }
    text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    NSLayoutConstraint.activate([
      dot.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
      dot.topAnchor.constraint(equalTo: cell.topAnchor, constant: 6),
      dot.widthAnchor.constraint(equalToConstant: 12), dot.heightAnchor.constraint(equalToConstant: 12),
      text.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 6),
      text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
      text.topAnchor.constraint(equalTo: cell.topAnchor, constant: 3),
      page.leadingAnchor.constraint(equalTo: text.leadingAnchor),
      page.topAnchor.constraint(equalTo: text.bottomAnchor, constant: 1),
    ])
    cell.toolTip = h.text
    return cell
  }

  // MARK: actions

  @objc private func rowClicked(_ sender: NSTableView) {
    guard !programmatic else { return }
    let row = sender.clickedRow >= 0 ? sender.clickedRow : sender.selectedRow
    guard row >= 0 else { return }
    if sender === outline {
      if let o = outline.item(atRow: row) as? PDFOutline, let d = o.destination ?? (o.action as? PDFActionGoTo)?.destination {
        delegate?.sidebarGo(to: d)
      }
    } else if sender === pagesTable {
      delegate?.sidebarGo(toPage: row)
    } else if row < highlights.count {
      delegate?.sidebarShowHighlight(highlights[row].id)
    }
  }

  private var clickedHighlight: Highlight? {
    let r = hlTable.clickedRow
    return r >= 0 && r < highlights.count ? highlights[r] : nil
  }

  @objc private func menuGo(_ sender: Any?) { if let h = clickedHighlight { delegate?.sidebarShowHighlight(h.id) } }
  @objc private func menuRemove(_ sender: Any?) { if let h = clickedHighlight { delegate?.sidebarRemoveHighlight(h.id) } }
  @objc private func menuCopy(_ sender: Any?) {
    guard let h = clickedHighlight else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(h.text, forType: .string)
  }
  @objc private func copyAll() { delegate?.sidebarCopyHighlights() }
}
