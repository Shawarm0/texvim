// Makes copy, search and highlights see the spaces between words in pdfTeX documents.
//
// pdfTeX leaves spaces out of the PDF, so PDFKit works them out: a gap counts as a space if it is
// wide enough compared with the width the font lists for character 32. In LaTeX's T1 fonts that
// character is the "visible space" (␣), about twice as wide as a real space, so in some fonts
// (Palatino, Times, Cochineal, ...) normal gaps looked too small and "two words" became "twowords".
//
// This lowers that one number in the copy of the file held in memory. It is only done when the
// font doesn't contain ␣, i.e. nothing on the page is drawn with it, so pages look the same.
// The file on disk is not changed. It works on the plain (uncompressed) font entries that
// texvim's latexmkrc asks pdfTeX for; other PDFs are left as they are.

import Foundation

func withRealSpaceWidths(_ original: Data) -> Data {
  func bytes(_ s: String) -> Data { Data(s.utf8) }
  let end = original.endIndex
  guard original.range(of: bytes("/FirstChar ")) != nil else { return original }

  func isDigit(_ b: UInt8) -> Bool { b >= 48 && b <= 57 }
  /// The whole number that starts at `i`.
  func number(_ i: Int) -> Int? {
    var j = i, n = 0
    while j < end, isDigit(original[j]), n < 1_000_000_000 { n = n * 10 + Int(original[j] - 48); j += 1 }
    return j > i ? n : nil
  }
  // where each object starts (just after "N 0 obj"), for objects that begin with "[" or "<<"
  var objects: [Int: Int] = [:]
  let marker = bytes(" 0 obj\n")
  var at = original.startIndex
  while let r = original.range(of: marker, in: at..<end) {
    at = r.upperBound
    guard at < end, original[at] == UInt8(ascii: "[") || original[at] == UInt8(ascii: "<") else { continue }
    var s = r.lowerBound
    while s > original.startIndex, isDigit(original[s - 1]), r.lowerBound - s < 9 { s -= 1 }
    if let n = number(s) { objects[n] = at }
  }
  let endobj = bytes("endobj")
  func body(_ start: Int) -> Range<Int>? {
    original.range(of: endobj, in: start..<end).map { start..<$0.lowerBound }
  }
  func value(_ key: String, in r: Range<Int>) -> Int? {
    original.range(of: bytes(key + " "), in: r).flatMap { number($0.upperBound) }
  }

  var out = original
  for (_, start) in objects where original[start] == UInt8(ascii: "<") {
    guard let dict = body(start), dict.count < 4096,
          let first = value("/FirstChar", in: dict), first <= 32,
          let last = value("/LastChar", in: dict), last >= 32,
          let widths = value("/Widths", in: dict).flatMap({ objects[$0] }), original[widths] == UInt8(ascii: "["),
          let array = body(widths),
          let info = value("/FontDescriptor", in: dict).flatMap({ objects[$0] }).flatMap(body),
          original.range(of: bytes("/CharSet ("), in: info) != nil,
          original.range(of: bytes("/visiblespace"), in: info) == nil,
          original.range(of: bytes("/space"), in: info) == nil
    else { continue }
    // step to entry 32 - first of the widths array
    var i = array.lowerBound + 1, entry = 0
    while i < array.upperBound {
      while i < array.upperBound, original[i] == 32 || original[i] == 10 { i += 1 }
      var j = i
      while j < array.upperBound, isDigit(original[j]) || original[j] == UInt8(ascii: ".") { j += 1 }
      if j == i { break }
      if entry == 32 - first {
        // same number of characters, so every position in the file stays valid
        if let w = number(i), w > 250, j - i >= 3 {
          out.replaceSubrange(i..<j, with: bytes("250" + (j - i > 3 ? "." + String(repeating: "0", count: j - i - 4) : "")))
        }
        break
      }
      entry += 1
      i = j
    }
  }
  return out
}
