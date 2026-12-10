// TexView: a small, flicker-free PDF viewer for texvim (SyncTeX both ways, text selection,
// search, highlights). This file is the entry point: command-line modes, then the app.
// Other files: App (menus, commands), Viewer (window), PagesView (pages, mouse), Sidebar,
// Highlights, Presentation, Render (page bitmaps, picker previews), Support (synctex, processes).

import Cocoa
import PDFKit

let argv = Array(CommandLine.arguments.dropFirst())

if argv.first == "--cli" {
  // Client mode: forward a command to the running viewer, launching it if needed.
  var cmd = parseKV(Array(argv.dropFirst()))
  if cmd["editor"] == nil, let e = editorAppPID() { cmd["editor"] = String(e) }
  if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty {
    if cmd["action"] == "reload" { exit(0) }
    if let f = NSWorkspace.shared.frontmostApplication { cmd["front"] = String(f.processIdentifier) }
    let cfg = NSWorkspace.OpenConfiguration()
    cfg.activates = false
    cfg.arguments = ["--payload"] + cmd.map { "\($0.key)=\($0.value)" }
    let sem = DispatchSemaphore(value: 0)
    NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: cfg) { _, _ in sem.signal() }
    while sem.wait(timeout: .now()) == .timedOut { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
  } else {
    DistributedNotificationCenter.default().postNotificationName(commandNote, object: nil, userInfo: cmd,
                                                                deliverImmediately: true)
  }
  exit(0)
}

if argv.first == "--probe", argv.count >= 5 {
  // Debug helper: what a double-click at page/x/y would select. Prints "x y w h" in page points or "none".
  guard let d = PDFDocument(url: URL(fileURLWithPath: argv[1])), let pg = Int(argv[2]),
        let x = Double(argv[3]), let y = Double(argv[4]) else { exit(1) }
  let v = PagesView()
  v.replace(with: d, visible: NSRect(x: 0, y: 0, width: 100_000, height: 100_000))
  let f = v.frames[pg - 1]
  if let b = v.contentBlock(at: NSPoint(x: f.minX + x, y: f.minY + y)) {
    print(Int(b.rect.minX - f.minX), Int(b.rect.minY - f.minY), Int(b.rect.width), Int(b.rect.height))
  } else { print("none") }
  exit(0)
}

if argv.first == "--preview-png", argv.count >= 6 {
  // texview --preview-png <pdf> <out.png> <pages> <width px> <height px> [background RRGGBB]
  guard let d = PDFDocument(url: URL(fileURLWithPath: argv[1])), let w = Int(argv[4]), let h = Int(argv[5])
  else { exit(1) }
  let pages = argv[3].split(separator: ",").compactMap { Int($0) }
  var bg = CGColor(gray: 0.1, alpha: 1)
  if argv.count >= 7, let v = UInt32(argv[6].replacingOccurrences(of: "#", with: ""), radix: 16) {
    bg = CGColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255,
                 blue: CGFloat(v & 255) / 255, alpha: 1)
  }
  guard let png = previewPNG(d, pages: pages.isEmpty ? [1] : pages, w: w, h: h, bg: bg) else { exit(1) }
  do { try png.write(to: URL(fileURLWithPath: argv[2])) } catch { exit(1) }
  exit(0)
}

if argv.first == "--ansi", argv.count >= 4 {
  // texview --ansi <pdf> <cols> <rows> [pages, e.g. 1 or 1,2] [cell height / width]
  guard let d = PDFDocument(url: URL(fileURLWithPath: argv[1])), let cols = Int(argv[2]), let rows = Int(argv[3])
  else { exit(1) }
  let pages = (argv.count >= 5 ? argv[4] : "1").split(separator: ",").compactMap { Int($0) }
  let aspect = argv.count >= 6 ? (Double(argv[5]) ?? 2.1) : 2.1
  let text = ansiPreview(d, pages: pages.isEmpty ? [1] : pages, cols: cols, rows: rows, cellAspect: aspect)
  FileHandle.standardOutput.write(text.data(using: .utf8)!)
  exit(0)
}

if argv.first == "--render-test", argv.count >= 3 {
  // Debug helper: render page 1 of a PDF to a PNG with the viewer's own renderer.
  let pageNo = argv.count >= 4 ? (Int(argv[3]) ?? 1) : 1
  guard let d = PDFDocument(url: URL(fileURLWithPath: argv[1])), let p = d.page(at: pageNo - 1),
        let img = renderPage(p, size: pageSize(p), scale: 2) else { exit(1) }
  let rep = NSBitmapImageRep(cgImage: img)
  try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: argv[2]))
  exit(0)
}

if let a = argv.first, a.hasPrefix("--"), a != "--payload" {
  // Unknown command-line mode (e.g. an older build): never fall through to launching the GUI.
  FileHandle.standardError.write("texview: unknown option \(a)\n".data(using: .utf8)!)
  exit(2)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
