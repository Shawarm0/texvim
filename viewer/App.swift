// The application: one window per PDF, the menu bar, commands from Neovim, and test hooks.

import Cocoa
import PDFKit

final class AppDelegate: NSObject, NSApplicationDelegate {
  var controllers: [String: ViewerController] = [:]
  private var shortcutsPanel: NSPanel?

  func applicationDidFinishLaunching(_ notification: Notification) {
    dlog("didFinishLaunching active=\(NSApp.isActive)")
    buildMenu()
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(onCommand(_:)), name: commandNote, object: nil,
      suspensionBehavior: .deliverImmediately)
    let args = CommandLine.arguments
    if let i = args.firstIndex(of: "--payload") {
      let cmd = parseKV(Array(args[(i + 1)...]))
      handle(cmd)
      // Launched in the background from the editor: never take keyboard focus away from it.
      if let f = Int32(cmd["front"] ?? ""), f > 0 {
        for delay in [0.0, 0.3, 1.0] {
          DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, NSApp.isActive, !self.userInteracted else { return }
            NSRunningApplication(processIdentifier: f)?.activate()
          }
        }
      }
    }
  }

  /// Set on the first real mouse/key event, so focus is only handed back if you did not click us.
  var userInteracted = false

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

  func applicationWillTerminate(_ notification: Notification) {
    for c in controllers.values { c.saveState() }
  }

  @objc func onCommand(_ n: Notification) {
    guard let info = n.userInfo as? [String: String] else { return }
    handle(info)
  }

  func handle(_ cmd: [String: String]) {
    guard let pdf = cmd["pdf"] else { return }
    let path = URL(fileURLWithPath: pdf).standardized.path
    let action = cmd["action"] ?? "sync"
    var c = controllers[path]
    if action.hasPrefix("test") {
      if debugLog, let ctl = c { test(action, cmd, ctl) }
      return
    }
    if c == nil {
      if action == "reload" { return }  // window was closed: don't pop it back up on every compile
      let nc = ViewerController(url: URL(fileURLWithPath: path))
      guard nc.firstLoad() else { return }
      controllers[path] = nc
      c = nc
      nc.window?.orderFrontRegardless()  // show without stealing keyboard focus from the editor
    } else if action == "reload" {
      c!.reload()
    } else {
      c!.reload()
      c!.window?.orderFrontRegardless()
    }
    guard let ctl = c else { return }
    if let nv = cmd["nvim"], !nv.isEmpty { ctl.nvim = nv }
    if let an = cmd["appname"], !an.isEmpty { ctl.appname = an }
    if let e = Int32(cmd["editor"] ?? ""), e > 0 { ctl.editorPID = e }
    if let l = Int(cmd["line"] ?? ""), let tex = cmd["tex"], !tex.isEmpty {
      ctl.forwardSearch(line: l, tex: tex, highlight: action != "reload", force: action == "sync" && cmd["force"] == "1")
    }
  }

  func windowWillClose(path: String) { controllers.removeValue(forKey: path) }

  // MARK: test hooks (only with `defaults write dev.texvim.viewer debug -bool true`)

  /// Drives the real event handlers so the behaviour can be checked without a person at the mouse.
  /// Page coordinates are PDF points from the page's top-left corner.
  private func test(_ action: String, _ cmd: [String: String], _ ctl: ViewerController) {
    let pages = ctl.pages
    func viewPoint(_ pg: String?, _ x: String?, _ y: String?) -> NSPoint? {
      guard let pg = Int(pg ?? ""), pg >= 1, pg <= pages.frames.count, let x = Double(x ?? ""), let y = Double(y ?? "")
      else { return nil }
      let f = pages.frames[pg - 1]
      return NSPoint(x: f.minX + x, y: f.minY + y)
    }
    func mouse(_ type: NSEvent.EventType, _ p: NSPoint, clicks: Int = 1, flags: NSEvent.ModifierFlags = []) -> NSEvent? {
      NSEvent.mouseEvent(with: type, location: pages.convert(p, to: nil), modifierFlags: flags,
                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: ctl.window?.windowNumber ?? 0,
                         context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)
    }
    switch action {
    case "test-click": // double-click → source
      if let p = viewPoint(cmd["page"], cmd["x"], cmd["y"]) { ctl.inverseSearch(at: p) }
    case "test-drag": // press at (x,y), drag to (x2,y2) on page2, release
      guard let a = viewPoint(cmd["page"], cmd["x"], cmd["y"]),
            let b = viewPoint(cmd["page2"] ?? cmd["page"], cmd["x2"], cmd["y2"]) else { return }
      let flags: NSEvent.ModifierFlags = cmd["shift"] == "1" ? [.shift] : []
      if let e = mouse(.leftMouseDown, a, flags: flags) { pages.mouseDown(with: e) }
      for k in 1...8 {
        let t = CGFloat(k) / 8
        if let e = mouse(.leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)) { pages.mouseDragged(with: e) }
      }
      if let e = mouse(.leftMouseUp, b) { pages.mouseUp(with: e) }
      dlog("test-drag: selection=\(String(reflecting: pages.selection?.string ?? "nil"))")
    case "test-word": // option-double-click
      guard let p = viewPoint(cmd["page"], cmd["x"], cmd["y"]), let e = mouse(.leftMouseDown, p, clicks: Int(cmd["clicks"] ?? "2") ?? 2, flags: [.option])
      else { return }
      pages.mouseDown(with: e)
      dlog("test-word: \(String(reflecting: pages.selection?.string ?? "nil"))")
    case "test-key": // type characters into the pages view
      for ch in cmd["keys"] ?? "" {
        let s = String(ch)
        if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                    windowNumber: ctl.window?.windowNumber ?? 0, context: nil, characters: s,
                                    charactersIgnoringModifiers: s, isARepeat: false, keyCode: 0) {
          pages.keyDown(with: e)
        }
      }
    case "test-send": // send a menu action, e.g. copy: or toggleDark:
      // to the window's controller: the test window is not key (it must not take focus away)
      let ok = NSApp.sendAction(Selector(cmd["sel"] ?? ""), to: ctl, from: nil)
      dlog("test-send \(cmd["sel"] ?? ""): \(ok)")
    case "test-tab":
      ctl.sidebar.tab = SidebarController.Tab(rawValue: Int(cmd["tab"] ?? "") ?? 0) ?? .contents
      ctl.setSidebar(shown: true)
    case "test-find":
      ctl.find(cmd["q"] ?? "", jump: true)
    case "test-highlight":
      ctl.highlightSelection(with: HighlightColor(rawValue: cmd["color"] ?? "") ?? ctl.highlightColor)
    case "test-menu": // context menu titles at a point
      guard let p = viewPoint(cmd["page"], cmd["x"], cmd["y"]) else { return }
      func titles(_ m: NSMenu) -> String {
        m.items.map { it in it.isSeparatorItem ? "|" : (it.submenu.map { s in "\(it.title)[\(titles(s))]" } ?? it.title) }
          .joined(separator: ", ")
      }
      dlog("test-menu: \(titles(ctl.contextMenu(at: p)))")
    case "test-state":
      let pb = NSPasteboard.general.string(forType: .string) ?? ""
      dlog("""
        test-state: window=\(ctl.window?.windowNumber ?? 0) subtitle=\(ctl.window?.subtitle ?? "") \
        fit=\(ctl.fitMode) mag=\(String(format: "%.3f", ctl.scroll.magnification)) dark=\(pages.dark) twoUp=\(pages.twoUp) \
        sidebar=\(!ctl.split.splitViewItems[0].isCollapsed) page=\(ctl.currentPage + 1) \
        highlights=\(ctl.store.items.map { "\($0.color.rawValue)@p\($0.page + 1)\($0.found ? "" : "!"):\(String(reflecting: $0.text))" }) \
        selection=\(String(reflecting: pages.selection?.string ?? "nil")) \
        pasteboard=\(String(reflecting: pb))
        """)
    default: break
    }
  }

  // MARK: shortcuts window

  @objc func showShortcuts(_ sender: Any?) {
    if let p = shortcutsPanel { p.makeKeyAndOrderFront(nil); return }
    let rows: [(String, String)] = [
      ("Mouse", ""),
      ("Drag", "select text"),
      ("Shift-click", "extend the selection"),
      ("⌥ double / triple-click", "select a word / line"),
      ("Double-click, ⌘-click", "jump to that line in Neovim"),
      ("Right-click", "copy, highlight, look up, copy page as image…"),
      ("Pinch, ⌘ scroll", "zoom"),
      ("", ""),
      ("Text", ""),
      ("⌘C  or  y", "copy (lines joined, hyphenation undone)"),
      ("⌥⌘C", "copy with the PDF's line breaks"),
      ("⌘A", "select all"),
      ("h", "highlight the selection (last colour)"),
      ("⌘Z", "undo highlight / removal"),
      ("Esc", "clear the selection, then the search"),
      ("", ""),
      ("Search", ""),
      ("⌘F  or  /", "search"),
      ("⏎ / ⇧⏎,  n / N,  ⌘G / ⇧⌘G", "next / previous match"),
      ("⌘E", "search for the selection"),
      ("", ""),
      ("Moving", ""),
      ("j k,  ↑ ↓", "scroll"),
      ("space / ⇧space,  d u", "screen down / up"),
      ("← →,  J K", "previous / next page"),
      ("g G,  12G", "first / last page, page 12"),
      ("⌥⌘G", "go to page…"),
      ("⌘[ ⌘],  ⌃O ⌃I", "back / forward (after links, contents, jumps)"),
      ("", ""),
      ("View", ""),
      ("+ −,  ⌘= ⌘−", "zoom in / out"),
      ("0 w,  ⌘0", "fit width"),
      ("f,  ⌘9", "fit page"),
      ("⌘1", "actual size"),
      ("t", "two pages side by side"),
      ("i,  ⇧⌘D", "dark pages"),
      ("s,  ⌃⌘S", "sidebar: contents / pages / highlights"),
      ("p,  ⇧⌘P", "present (Esc to leave, b = black screen)"),
      ("?", "this list"),
    ]
    let text = NSMutableAttributedString()
    let para = NSMutableParagraphStyle()
    para.tabStops = [NSTextTab(textAlignment: .left, location: 220)]
    para.headIndent = 220
    para.lineSpacing = 2
    for (k, v) in rows {
      if v.isEmpty && !k.isEmpty {
        text.append(NSAttributedString(string: k + "\n", attributes: [
          .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.labelColor,
        ]))
      } else if k.isEmpty {
        text.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 6)]))
      } else {
        text.append(NSAttributedString(string: k + "\t", attributes: [
          .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: NSColor.labelColor, .paragraphStyle: para,
        ]))
        text.append(NSAttributedString(string: v + "\n", attributes: [
          .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: para,
        ]))
      }
    }
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 640),
                        styleMask: [.titled, .closable, .utilityWindow, .resizable], backing: .buffered, defer: false)
    panel.title = "TexView Shortcuts"
    panel.isReleasedWhenClosed = false
    let sv = NSTextView.scrollableTextView()
    let tv = sv.documentView as! NSTextView
    tv.isEditable = false
    tv.drawsBackground = false
    tv.textContainerInset = NSSize(width: 16, height: 14)
    tv.textStorage?.setAttributedString(text)
    panel.contentView = sv
    panel.center()
    panel.makeKeyAndOrderFront(nil)
    shortcutsPanel = panel
  }

  // MARK: menu bar

  private func buildMenu() {
    let main = NSMenu()
    func menu(_ title: String, _ build: (NSMenu) -> Void) -> NSMenu {
      let item = NSMenuItem()
      let m = NSMenu(title: title)
      build(m)
      item.submenu = m
      main.addItem(item)
      return m
    }
    func add(_ m: NSMenu, _ title: String, _ action: Selector?, _ key: String = "",
             _ mods: NSEvent.ModifierFlags = [.command], tag: Int = 0) {
      let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
      it.keyEquivalentModifierMask = mods
      it.tag = tag
      m.addItem(it)
    }

    _ = menu("TexView") { m in
      add(m, "About TexView", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", [])
      add(m, "Keyboard Shortcuts", #selector(showShortcuts(_:)), "/", [.command, .shift])
      m.addItem(.separator())
      add(m, "Hide TexView", #selector(NSApplication.hide(_:)), "h")
      add(m, "Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
      m.addItem(.separator())
      add(m, "Quit TexView", #selector(NSApplication.terminate(_:)), "q")
    }
    _ = menu("File") { m in
      add(m, "Open in Preview", #selector(ViewerController.openInPreview(_:)), "o")
      add(m, "Show in Finder", #selector(ViewerController.revealInFinder(_:)), "r", [.command, .shift])
      m.addItem(.separator())
      add(m, "Export with Highlights…", #selector(ViewerController.exportWithHighlights(_:)), "e", [.command, .shift])
      add(m, "Print…", #selector(ViewerController.printDocument(_:)), "p")
      m.addItem(.separator())
      add(m, "Close", #selector(NSWindow.performClose(_:)), "w")
    }
    _ = menu("Edit") { m in
      add(m, "Undo", Selector(("undo:")), "z")
      add(m, "Redo", Selector(("redo:")), "z", [.command, .shift])
      m.addItem(.separator())
      add(m, "Cut", #selector(NSText.cut(_:)), "x")
      add(m, "Copy", #selector(ViewerController.copy(_:)), "c")
      add(m, "Copy with Line Breaks", #selector(ViewerController.copyRaw(_:)), "c", [.command, .option])
      add(m, "Paste", #selector(NSText.paste(_:)), "v")
      add(m, "Select All", #selector(NSText.selectAll(_:)), "a")
      m.addItem(.separator())
      let hl = NSMenuItem(title: "Highlight", action: nil, keyEquivalent: "")
      let sub = NSMenu(title: "Highlight")
      for (n, c) in HighlightColor.allCases.enumerated() {
        let it = NSMenuItem(title: c.title, action: #selector(ViewerController.highlightMenu(_:)), keyEquivalent: "\(n + 1)")
        it.keyEquivalentModifierMask = [.command, .control]
        it.representedObject = c.rawValue
        it.image = c.swatch
        sub.addItem(it)
      }
      hl.submenu = sub
      m.addItem(hl)
      add(m, "Copy All Highlights", #selector(ViewerController.copyAllHighlights(_:)), "")
      add(m, "Remove All Highlights…", #selector(ViewerController.removeAllHighlights(_:)), "")
      m.addItem(.separator())
      let find = NSMenuItem(title: "Find", action: nil, keyEquivalent: "")
      let fm = NSMenu(title: "Find")
      add(fm, "Find…", #selector(ViewerController.showFind(_:)), "f")
      add(fm, "Find Next", #selector(ViewerController.findNext(_:)), "g")
      add(fm, "Find Previous", #selector(ViewerController.findPrevious(_:)), "g", [.command, .shift])
      add(fm, "Use Selection for Find", #selector(ViewerController.useSelectionForFind(_:)), "e")
      find.submenu = fm
      m.addItem(find)
      add(m, "Look Up", #selector(ViewerController.lookUpSelection(_:)), "d", [.command, .control])
    }
    _ = menu("View") { m in
      add(m, "Show Sidebar", #selector(ViewerController.toggleSidebarPanel(_:)), "s", [.command, .control])
      add(m, "Contents", #selector(ViewerController.showSidebarTab(_:)), "1", [.command, .option], tag: 0)
      add(m, "Pages", #selector(ViewerController.showSidebarTab(_:)), "2", [.command, .option], tag: 1)
      add(m, "Highlights", #selector(ViewerController.showSidebarTab(_:)), "3", [.command, .option], tag: 2)
      m.addItem(.separator())
      add(m, "Zoom In", #selector(ViewerController.zoomIn(_:)), "=")
      add(m, "Zoom Out", #selector(ViewerController.zoomOut(_:)), "-")
      add(m, "Fit Width", #selector(ViewerController.zoomFit(_:)), "0")
      add(m, "Fit Page", #selector(ViewerController.zoomFitPage(_:)), "9")
      add(m, "Actual Size", #selector(ViewerController.zoomActual(_:)), "1")
      m.addItem(.separator())
      add(m, "Two Pages", #selector(ViewerController.toggleTwoPages(_:)), "")
      add(m, "Dark Pages", #selector(ViewerController.toggleDark(_:)), "d", [.command, .shift])
      m.addItem(.separator())
      add(m, "Present", #selector(ViewerController.startPresentation(_:)), "p", [.command, .shift])
    }
    _ = menu("Go") { m in
      add(m, "Next Page", #selector(ViewerController.nextPage(_:)), String(UnicodeScalar(NSDownArrowFunctionKey)!), [.option])
      add(m, "Previous Page", #selector(ViewerController.previousPage(_:)), String(UnicodeScalar(NSUpArrowFunctionKey)!), [.option])
      add(m, "First Page", #selector(ViewerController.firstPage(_:)), String(UnicodeScalar(NSUpArrowFunctionKey)!))
      add(m, "Last Page", #selector(ViewerController.lastPage(_:)), String(UnicodeScalar(NSDownArrowFunctionKey)!))
      add(m, "Go to Page…", #selector(ViewerController.goToPageDialog(_:)), "g", [.command, .option])
      m.addItem(.separator())
      add(m, "Back", #selector(ViewerController.goBack(_:)), "[")
      add(m, "Forward", #selector(ViewerController.goForward(_:)), "]")
    }
    let win = menu("Window") { m in
      add(m, "Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
      add(m, "Zoom", #selector(NSWindow.performZoom(_:)), "")
    }
    NSApp.windowsMenu = win
    let help = menu("Help") { m in
      add(m, "TexView Shortcuts", #selector(showShortcuts(_:)), "?")
    }
    NSApp.helpMenu = help
    NSApp.mainMenu = main
  }
}
