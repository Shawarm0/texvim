// Process, SyncTeX and logging helpers shared by the viewer and its command-line modes.

import Cocoa

let bundleID = "dev.texvim.viewer"
var debugLog = UserDefaults.standard.bool(forKey: "debug")
let debugFile = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/TexView.log")
func dlog(_ s: @autoclosure () -> String) {
  guard debugLog else { return }
  let line = "\(Date().timeIntervalSince1970) \(s())\n"
  if let h = try? FileHandle(forWritingTo: debugFile) {
    h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
  } else {
    try? Data(line.utf8).write(to: debugFile)
  }
}
let commandNote = Notification.Name("dev.texvim.viewer.command")

func parseKV(_ items: [String]) -> [String: String] {
  var d: [String: String] = [:]
  for it in items {
    let kv = it.split(separator: "=", maxSplits: 1).map(String.init)
    if kv.count == 2 { d[kv[0]] = kv[1] }
  }
  return d
}

// MARK: - Processes

func findSynctex() -> String {
  let candidates = ["/Library/TeX/texbin/synctex", "/opt/homebrew/bin/synctex", "/usr/local/bin/synctex"]
  return candidates.first { FileManager.default.isExecutableFile(atPath: $0) } ?? "/Library/TeX/texbin/synctex"
}

@discardableResult
func runProcess(_ exe: String, _ args: [String], env: [String: String] = [:], timeout: TimeInterval? = nil) -> String {
  let p = Process()
  p.executableURL = URL(fileURLWithPath: exe)
  p.arguments = args
  if !env.isEmpty {
    p.environment = ProcessInfo.processInfo.environment.merging(env) { _, new in new }
  }
  let out = Pipe()
  p.standardOutput = out
  p.standardError = FileHandle.nullDevice
  do { try p.run() } catch { return "" }
  if let timeout {
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
  }
  let data = out.fileHandleForReading.readDataToEndOfFile()
  p.waitUntilExit()
  return String(decoding: data, as: UTF8.self)
}

func parentPID(of pid: pid_t) -> pid_t {
  var info = kinfo_proc()
  var size = MemoryLayout<kinfo_proc>.stride
  var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
  guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return 0 }
  return info.kp_eproc.e_ppid
}

/// The GUI app (terminal) that runs the Neovim which invoked us, found by walking up the process tree.
func editorAppPID() -> pid_t? {
  var pid = getppid()
  for _ in 0..<32 {
    if pid <= 1 { return nil }
    if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular { return pid }
    pid = parentPID(of: pid)
  }
  return nil
}

// MARK: - SyncTeX

struct SyncBox { let page: Int; let h: CGFloat; let v: CGFloat; let w: CGFloat; let ht: CGFloat }

/// Source -> PDF. Returns the boxes SyncTeX reports for `line` of `tex`.
func synctexView(pdf: String, line: Int, tex: String) -> [SyncBox] {
  let out = runProcess(findSynctex(), ["view", "-i", "\(line):0:\(tex)", "-o", pdf])
  var boxes: [SyncBox] = []
  var cur: [String: String] = [:]
  func flush() {
    if let p = Int(cur["Page"] ?? ""), let h = Double(cur["h"] ?? ""), let v = Double(cur["v"] ?? "") {
      boxes.append(SyncBox(page: p, h: h, v: v, w: Double(cur["W"] ?? "") ?? 0, ht: Double(cur["H"] ?? "") ?? 0))
    }
    cur = [:]
  }
  for raw in out.split(separator: "\n") {
    let kv = raw.split(separator: ":", maxSplits: 1).map(String.init)
    guard kv.count == 2 else { continue }
    if kv[0] == "Output" { flush() }
    cur[kv[0]] = kv[1]
  }
  flush()
  return boxes
}

/// PDF -> source. `x`, `y` are in PDF points from the page's top-left corner.
func synctexEdit(pdf: String, page: Int, x: CGFloat, y: CGFloat) -> (file: String, line: Int)? {
  let out = runProcess(findSynctex(), ["edit", "-o", "\(page):\(Int(x)):\(Int(y)):\(pdf)"])
  var file: String?
  var line: Int?
  for raw in out.split(separator: "\n") {
    if raw.hasPrefix("Input:") { file = String(raw.dropFirst(6)) }
    if raw.hasPrefix("Line:"), line == nil { line = Int(raw.dropFirst(5)) }
  }
  guard let f = file, let l = line, l > 0 else { return nil }
  return (URL(fileURLWithPath: f).standardized.path, l)
}
