// TexView Web: texvim's PDF viewer for Windows and Linux (and macOS without Xcode tools).
// Served by Neovim itself (lua/texvim/web.lua); renders with Mozilla's PDF.js (bundled, in pdfjs/).
//
// What it does, like the native macOS TexView:
//  * reloads after every compile without flashing: the new PDF is rendered in a hidden second
//    pane at the same zoom and scroll position, and swapped in only once its pages are drawn
//  * double-click jumps to the source line in Neovim (SyncTeX); Neovim's cursor line is shown here
//  * text selection with a proper copy (lines of a paragraph joined, hyphenation undone)
//  * highlights that follow their text across recompiles, search, contents, thumbnails,
//    dark pages, two-up, presentation, back/forward, vim-style keys

import * as pdfjsLib from "/app/pdfjs/pdf.min.mjs";
globalThis.pdfjsLib = pdfjsLib;
const pv = await import("/app/pdfjs/pdf_viewer.mjs");
pdfjsLib.GlobalWorkerOptions.workerSrc = "/app/pdfjs/pdf.worker.min.mjs";

const docId = location.pathname.split("/").pop();
const token = new URLSearchParams(location.search).get("t") || "";
const api = (path) => `${path}?t=${encodeURIComponent(token)}`;
const $ = (s, el = document) => el.querySelector(s);
const h = (tag, cls, text) => {
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  if (text != null) e.textContent = text;
  return e;
};
const store = {
  get(k, d) { try { const v = localStorage.getItem("texview." + k); return v === null ? d : JSON.parse(v); } catch { return d; } },
  set(k, v) { try { localStorage.setItem("texview." + k, JSON.stringify(v)); } catch {} },
};
const median = (a) => (a.length ? [...a].sort((x, y) => x - y)[a.length >> 1] : null);

const COLORS = { yellow: "#ffe65c", green: "#9fe89f", blue: "#9eccff", pink: "#ffaad4", purple: "#ccb5ff" };

const S = {
  pane: null,            // the Pane on screen
  loading: null,         // promise of a reload in progress
  reloadAgain: false,
  version: -1,
  highlights: [],        // {id, text, raw, page, rects: [[x, y, w, h]] in PDF points from the page's top-left, color, created, lost}
  hlColor: store.get("hlColor", "yellow"),
  dark: store.get("dark", false),
  query: "",
  back: [], fwd: [],
  count: "",
  undo: [],
  thumbs: new Map(),
  connected: false,
};

// MARK: - one PDF.js viewer

class Pane {
  constructor() {
    this.el = h("div", "pane buffer");
    this.el.tabIndex = -1;
    this.viewerEl = h("div", "pdfViewer");
    this.el.append(this.viewerEl);
    $("#stage").append(this.el);
    this.bus = new pv.EventBus();
    this.link = new pv.PDFLinkService({ eventBus: this.bus, externalLinkTarget: pv.LinkTarget.BLANK });
    this.find = new pv.PDFFindController({ eventBus: this.bus, linkService: this.link });
    this.viewer = new pv.PDFViewer({
      container: this.el, viewer: this.viewerEl, eventBus: this.bus, linkService: this.link,
      findController: this.find, textLayerMode: 1, annotationMode: pdfjsLib.AnnotationMode.ENABLE,
      maxCanvasPixels: 2 ** 25,
    });
    this.link.setViewer(this.viewer);
    // links inside the document: remember where we were (for back)
    const go = this.link.goToDestination.bind(this.link);
    this.link.goToDestination = (dest) => { pushHistory(); return go(dest); };
    this.texts = new Map(); // page index -> {str, items}
    this.doc = null;
  }

  async open(data) {
    this.task = pdfjsLib.getDocument({
      data, cMapUrl: "/app/pdfjs/cmaps/", cMapPacked: true, standardFontDataUrl: "/app/pdfjs/standard_fonts/",
      wasmUrl: "/app/pdfjs/wasm/", iccUrl: "/app/pdfjs/iccs/", isEvalSupported: false,
    });
    this.doc = await this.task.promise;
    const ready = new Promise((r) => this.bus.on("pagesinit", r, { once: true }));
    this.viewer.setDocument(this.doc);
    this.link.setDocument(this.doc);
    await ready;
  }

  page(i) { return this.viewer.getPageView(i); }
  get count() { return this.viewer.pagesCount; }

  /** Page size in PDF points and CSS pixels per point, for page index i. */
  geom(i) {
    const v = this.page(i);
    const [x0, y0, x1, y1] = (v.pdfPage?.view ?? v.viewport.viewBox);
    const w = x1 - x0, hgt = y1 - y0;
    return { v, w, h: hgt, k: v.div.clientWidth / w, x0, y1 };
  }

  /** The page under a client point, with the point in PDF points from the page's top-left. */
  hit(cx, cy) {
    for (let i = 0; i < this.count; i++) {
      const v = this.page(i);
      const r = v.div.getBoundingClientRect();
      if (cx >= r.left && cx <= r.right && cy >= r.top && cy <= r.bottom) {
        const g = this.geom(i);
        return { i, x: (cx - r.left) / g.k, y: (cy - r.top) / g.k, rect: r, g };
      }
    }
    return null;
  }

  /** Text of a page, as one string with a space at each line end, plus the items. Cached. */
  async text(i) {
    if (this.texts.has(i)) return this.texts.get(i);
    const page = await this.doc.getPage(i + 1);
    const tc = await page.getTextContent();
    let str = "";
    const starts = [];
    for (const it of tc.items) {
      if (!("str" in it)) continue;
      starts.push([str.length, it]);
      str += it.str;
      if (it.hasEOL && !/\s$/.test(str)) str += " ";
    }
    const t = { norm: normalize(str), raw: str, starts, view: page.view };
    this.texts.set(i, t);
    return t;
  }

  destroy() {
    this.el.remove();
    try {
      this.viewer.setDocument(null);
      this.link.setDocument(null);
      this.task?.destroy();
    } catch (e) { console.warn("texview: cleanup", e); }
  }
}

const normalize = (s) => s.replace(/\s+/g, " ");

// MARK: - loading and flicker-free reloading

async function fetchPDF() {
  const res = await fetch(api(`/pdf/${docId}`), { cache: "no-store" });
  if (!res.ok) throw new Error(`PDF not available (${res.status})`);
  return new Uint8Array(await res.arrayBuffer());
}

function waitRendered(pane, ms = 2500) {
  return new Promise((resolve) => {
    let done = false;
    const finish = () => { if (!done) { done = true; pane.bus.off("pagerendered", check); resolve(); } };
    const check = () => {
      const vis = pane.viewer._getVisiblePages().views;
      if (vis.length && vis.every((v) => v.view.renderingState === pv.RenderingStates.FINISHED)) finish();
    };
    pane.bus.on("pagerendered", check);
    setTimeout(finish, ms);
    pane.viewer.update();
    check();
  });
}

async function load() {
  if (S.loading) { S.reloadAgain = true; return S.loading; }
  S.loading = (async () => {
    try {
      const data = await fetchPDF();
      const old = S.pane;
      const next = new Pane();
      wire(next);
      await next.open(data);
      next.viewer.spreadMode = store.get(`twoUp.${docId}`, false) ? pv.SpreadMode.ODD : pv.SpreadMode.NONE;
      if (old) {
        next.viewer.currentScaleValue = old.viewer.currentScaleValue;
        next.el.scrollTop = old.el.scrollTop;
        next.el.scrollLeft = old.el.scrollLeft;
      } else {
        const v = store.get(`view.${docId}`, null);
        next.viewer.currentScaleValue = v?.scale || "page-width";
        if (v && v.page < next.count) {
          next.el.scrollTop = pageTop(next, v.page) + v.frac * next.page(v.page).div.offsetHeight;
        }
      }
      await waitRendered(next);
      if (old) { // the user may have scrolled meanwhile
        next.el.scrollTop = old.el.scrollTop;
        next.el.scrollLeft = old.el.scrollLeft;
        await waitRendered(next, 400);
      }
      next.el.classList.replace("buffer", "live");
      S.pane = next;
      if (old) old.destroy();
      next.el.focus({ preventScroll: true });
      documentChanged();
      $("#banner").hidden = true;
    } catch (e) {
      banner(`Could not load the PDF: ${e.message}`);
    } finally {
      S.loading = null;
    }
    if (S.reloadAgain) { S.reloadAgain = false; return load(); }
  })();
  return S.loading;
}

function documentChanged() {
  updatePageInfo();
  buildOutline();
  S.thumbs.clear();
  if (!$("#tab-pages").hidden) buildThumbs();
  resolveHighlights();
  if (S.query) find(S.query, { again: false, quiet: true });
}

/** Events of one pane: layers on pages, page changes, search results. */
function wire(pane) {
  pane.bus.on("pagerendered", ({ pageNumber }) => drawHighlights(pane, pageNumber - 1));
  pane.bus.on("textlayerrendered", ({ pageNumber }) => placePending(pane, pageNumber - 1));
  pane.bus.on("pagechanging", () => { if (pane === S.pane) updatePageInfo(true); });
  pane.bus.on("scalechanging", () => { if (pane === S.pane) saveView(); });
  pane.bus.on("updatefindmatchescount", ({ matchesCount }) => { if (pane === S.pane) showCount(matchesCount); });
  pane.bus.on("updatefindcontrolstate", ({ state, matchesCount }) => {
    if (pane !== S.pane) return;
    if (state === pv.FindState.NOT_FOUND) $("#searchCount").textContent = S.query ? "no matches" : "";
    else if (matchesCount) showCount(matchesCount);
  });
  pane.el.addEventListener("scroll", () => { if (pane === S.pane) { updatePageInfo(); saveViewSoon(); } }, { passive: true });
}

// MARK: - connection to Neovim

function connect() {
  const es = new EventSource(api(`/events/${docId}`));
  es.addEventListener("hello", (e) => {
    const d = JSON.parse(e.data);
    S.connected = true;
    $("#docName").textContent = d.name;
    document.title = d.name;
    S.path = d.path;
    $("#banner").hidden = true;
    if (!S.pane || d.version !== S.version) { S.version = d.version; load(); }
  });
  es.addEventListener("reload", (e) => { S.version = JSON.parse(e.data).version; load(); });
  es.addEventListener("sync", (e) => { const d = JSON.parse(e.data); (S.loading || Promise.resolve()).then(() => forward(d)); });
  es.addEventListener("bye", () => { S.connected = false; banner("Neovim was closed. This window reconnects when you open the document again."); });
  es.onerror = () => {
    if (S.connected) banner("Not connected to Neovim. Reconnecting…");
    S.connected = false;
  };
}

function banner(text) { const b = $("#banner"); b.textContent = text; b.hidden = false; }

// MARK: - page info, view state, history

let badgeTimer;
let lastPage = -1;
/** Top of page i in the pane's scroll coordinates (works in two-up mode too). */
function pageTop(p, i) {
  return p.page(i).div.getBoundingClientRect().top - p.el.getBoundingClientRect().top + p.el.scrollTop;
}
/** The page at the middle of the window (from the geometry: PDF.js updates its own page
 *  number only after the scroll event). */
function currentPage(at = 0.5) {
  const p = S.pane;
  if (!p) return 0;
  const y = p.el.scrollTop + p.el.clientHeight * at;
  for (let i = 0; i < p.count; i++) if (pageTop(p, i) + p.page(i).div.offsetHeight + 7 >= y) return i;
  return p.count - 1;
}

function updatePageInfo(changed) {
  if (!S.pane) return;
  const i = currentPage(), n = S.pane.count;
  $("#pageInfo").textContent = `Page ${i + 1} of ${n}`;
  if (i !== lastPage) {
    if (lastPage >= 0 && changed !== false) {
      const b = $("#badge");
      b.textContent = `${i + 1} / ${n}`;
      b.classList.add("show");
      clearTimeout(badgeTimer);
      badgeTimer = setTimeout(() => b.classList.remove("show"), 1100);
    }
    lastPage = i;
    for (const t of document.querySelectorAll(".thumb")) t.classList.toggle("current", +t.dataset.i === i);
    const cur = $(`.thumb[data-i="${i}"]`);
    if (cur && !$("#tab-pages").hidden) cur.scrollIntoView({ block: "nearest" });
  }
}

function spot() {
  const p = S.pane, i = currentPage(0), d = p.page(i).div;
  return { page: i, frac: (p.el.scrollTop - pageTop(p, i)) / d.offsetHeight };
}
function goSpot(s) {
  const p = S.pane;
  if (!p || s.page >= p.count) return;
  p.el.scrollTop = pageTop(p, s.page) + s.frac * p.page(s.page).div.offsetHeight;
}
function pushHistory() {
  if (!S.pane) return;
  S.back.push(spot());
  if (S.back.length > 100) S.back.shift();
  S.fwd = [];
}
function goBack() { const s = S.back.pop(); if (!s) return; S.fwd.push(spot()); goSpot(s); }
function goForward() { const s = S.fwd.pop(); if (!s) return; S.back.push(spot()); goSpot(s); }

let saveTimer;
function saveViewSoon() { clearTimeout(saveTimer); saveTimer = setTimeout(saveView, 400); }
function saveView() {
  if (!S.pane) return;
  store.set(`view.${docId}`, { scale: S.pane.viewer.currentScaleValue, ...spot() });
}
addEventListener("beforeunload", saveView);

function goToPage(i, record = true) {
  const p = S.pane;
  if (!p) return;
  i = Math.max(0, Math.min(p.count - 1, i));
  if (record) pushHistory();
  p.el.scrollTop = pageTop(p, i) - 7;
}

function scrollBy(dy) { if (S.pane) S.pane.el.scrollTop += dy; }

function setScale(v) {
  if (!S.pane) return;
  S.pane.viewer.currentScaleValue = String(v);
  saveView();
}
function zoom(f) {
  if (!S.pane) return;
  const v = S.pane.viewer;
  v.currentScale = Math.max(0.2, Math.min(8, v.currentScale * f));
  saveView();
}

function toggleTwoUp() {
  const twoUp = !store.get(`twoUp.${docId}`, false);
  store.set(`twoUp.${docId}`, twoUp);
  const s = spot();
  S.pane.viewer.spreadMode = twoUp ? pv.SpreadMode.ODD : pv.SpreadMode.NONE;
  if (S.pane.viewer.currentScaleValue === "page-width") setScale("page-width");
  goSpot(s);
}

function setDark(on) {
  S.dark = on;
  store.set("dark", on);
  document.body.classList.toggle("dark", on);
  $("#btnDark").classList.toggle("on", on);
}

// MARK: - SyncTeX

/** Neovim → PDF: scroll to the line (only if it is off-screen, unless forced) and flash it. */
function forward({ boxes, force, flash }) {
  const p = S.pane;
  if (!p || !boxes.length) return;
  const first = boxes[0];
  const i = first.page - 1;
  if (i < 0 || i >= p.count) return;
  let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
  for (const b of boxes) {
    if (b.page !== first.page || Math.abs(b.v - first.v) >= 40) continue;
    const ht = Math.max(b.ht, 9);
    x0 = Math.min(x0, b.h - 3); y0 = Math.min(y0, b.v - ht - 2);
    x1 = Math.max(x1, b.h - 3 + Math.max(b.w, 24) + 6); y1 = Math.max(y1, b.v + 4);
  }
  const g = p.geom(i);
  const top = pageTop(p, i) + y0 * g.k, bottom = pageTop(p, i) + y1 * g.k;
  const el = p.el;
  if (force || top < el.scrollTop || bottom > el.scrollTop + el.clientHeight) {
    el.scrollTop = (top + bottom) / 2 - el.clientHeight * 0.35;
  }
  if (flash) flashRect(p, i, [x0, y0, x1 - x0, y1 - y0]);
}

function flashRect(pane, i, [x, y, w, hh]) {
  const g = pane.geom(i);
  for (const old of document.querySelectorAll(".flash")) old.remove();
  const f = h("div", "flash");
  Object.assign(f.style, { left: `${(x / g.w) * 100}%`, top: `${(y / g.h) * 100}%`, width: `${(w / g.w) * 100}%`, height: `${(hh / g.h) * 100}%` });
  g.v.div.append(f);
  setTimeout(() => f.remove(), 1600);
}

/** PDF → Neovim: the click must be on content (a line of text, an equation, a figure...). */
async function inverse(cx, cy) {
  const p = S.pane;
  const hit = p?.hit(cx, cy);
  if (!hit) return;
  const block = contentBlock(p, hit);
  if (!block) return;
  flashRect(p, hit.i, block);
  try {
    await fetch(api(`/api/${docId}/inverse`), {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ page: hit.i + 1, x: Math.round(hit.x), y: Math.round(hit.y) }),
    });
  } catch { banner("Not connected to Neovim."); }
}

/** The visual line or object under the click, from the rendered page's pixels (see the macOS
 *  TexView's PagesView.contentBlock): [x, y, w, h] in points, or null on blank paper. */
function contentBlock(pane, hit) {
  const canvas = hit.g.v.div.querySelector(".canvasWrapper canvas");
  if (!canvas) return [hit.x - 40, hit.y - 6, 80, 12];
  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  const s = canvas.width / hit.g.w; // canvas pixels per point
  const gw = Math.ceil(hit.g.w), py = Math.floor(hit.y), px = Math.floor(hit.x);
  const top0 = Math.max(0, py - 140), bot0 = Math.min(Math.floor(hit.g.h) - 1, py + 140);
  const gh = bot0 - top0 + 1;
  let img;
  try { img = ctx.getImageData(0, Math.floor(top0 * s), canvas.width, Math.ceil(gh * s)); } catch { return [hit.x - 40, hit.y - 6, 80, 12]; }
  const W = img.width, H = img.height, d = img.data;
  const px3 = (x, y) => { const o = (y * W + x) * 4; return [d[o], d[o + 1], d[o + 2]]; };
  const dist = (a, b) => Math.abs(a[0] - b[0]) + Math.abs(a[1] - b[1]) + Math.abs(a[2] - b[2]);
  // background: the most common colour along the band's edges
  const samples = [];
  for (let k = 0; k < 10; k++) {
    const fx = 2 + Math.floor(((W - 5) * k) / 9), fy = Math.floor(((H - 1) * k) / 9);
    samples.push(px3(fx, 0), px3(fx, H - 1), px3(2, fy), px3(W - 3, fy));
  }
  let bg = samples[0], best = -1;
  for (const a of samples) {
    const n = samples.filter((b) => dist(a, b) < 30).length;
    if (n > best) { best = n; bg = a; }
  }
  const grid = new Uint8Array(gw * gh);
  for (let gy = 0; gy < gh; gy++) {
    const y0 = Math.min(H - 1, Math.floor(gy * s)), y1 = Math.min(H, Math.max(y0 + 1, Math.floor((gy + 1) * s)));
    for (let gx = 0; gx < gw; gx++) {
      const x0 = Math.min(W - 1, Math.floor(gx * s)), x1 = Math.min(W, Math.max(x0 + 1, Math.floor((gx + 1) * s)));
      let found = 0;
      for (let yy = y0; yy < y1 && !found; yy++) for (let xx = x0; xx < x1; xx++) if (dist(px3(xx, yy), bg) > 90) { found = 1; break; }
      grid[gy * gw + gx] = found;
    }
  }
  const ink = (x, y) => x >= 0 && x < gw && y >= 0 && y < gh && grid[y * gw + x] === 1;
  const cy = py - top0;
  let seed = null, bestD = Infinity;
  for (let y = cy - 8; y <= cy + 8; y++) for (let x = px - 8; x <= px + 8; x++) {
    if (!ink(x, y)) continue;
    const dd = (x - px) ** 2 + (y - cy) ** 2;
    if (dd < bestD) { bestD = dd; seed = [x, y]; }
  }
  if (!seed || bestD > 64) return null;
  const grow = (reach, vreach) => {
    const seen = new Uint8Array(gw * gh);
    const stack = [seed];
    seen[seed[1] * gw + seed[0]] = 1;
    let [minX, minY] = seed, [maxX, maxY] = seed;
    while (stack.length) {
      const [x, y] = stack.pop();
      minX = Math.min(minX, x); maxX = Math.max(maxX, x); minY = Math.min(minY, y); maxY = Math.max(maxY, y);
      if (maxY - minY > 220) break;
      for (let dy = -vreach; dy <= vreach; dy++) for (let dx = -reach; dx <= reach; dx++) {
        const nx = x + dx, ny = y + dy;
        if (ink(nx, ny) && !seen[ny * gw + nx]) { seen[ny * gw + nx] = 1; stack.push([nx, ny]); }
      }
    }
    return [minX, minY, maxX, maxY];
  };
  let b = grow(8, 1);
  const height = b[3] - b[1] + 1;
  if (height > 13) b = grow(Math.min(40, Math.max(8, Math.floor((height * 3) / 2))), 2);
  return [b[0] - 2.5, b[1] + top0 - 2, b[2] - b[0] + 6, b[3] - b[1] + 5];
}

// MARK: - selected text: lines, copy

/** The text layer pieces inside the selection, grouped into visual lines, in PDF points. */
function selectedLines() {
  const sel = getSelection();
  if (!S.pane || !sel.rangeCount || sel.isCollapsed) return null;
  const range = sel.getRangeAt(0);
  if (!S.pane.el.contains(range.commonAncestorContainer)) return null;
  const pieces = [];
  const walker = document.createTreeWalker(range.commonAncestorContainer.nodeType === 3
    ? range.commonAncestorContainer.parentNode : range.commonAncestorContainer, NodeFilter.SHOW_TEXT);
  for (let n = walker.currentNode.nodeType === 3 ? walker.currentNode : walker.nextNode(); n; n = walker.nextNode()) {
    if (!range.intersectsNode(n) || !n.parentElement.closest(".textLayer")) continue;
    let a = 0, b = n.length;
    if (n === range.startContainer) a = range.startOffset;
    if (n === range.endContainer) b = range.endOffset;
    if (b <= a) continue;
    const r = document.createRange();
    r.setStart(n, a); r.setEnd(n, b);
    const rect = r.getBoundingClientRect();
    if (rect.width < 0.5 || rect.height < 0.5) continue;
    const hit = S.pane.hit(rect.left + rect.width / 2, rect.top + rect.height / 2);
    if (!hit) continue;
    const pr = hit.rect, k = hit.g.k;
    pieces.push({ page: hit.i, text: n.data.slice(a, b), x0: (rect.left - pr.left) / k, x1: (rect.right - pr.left) / k,
      y0: (rect.top - pr.top) / k, y1: (rect.bottom - pr.top) / k, range: r });
  }
  return groupLines(pieces);
}

function groupLines(pieces) {
  const lines = [];
  for (const p of pieces) {
    const l = lines[lines.length - 1];
    const mid = (p.y0 + p.y1) / 2;
    if (l && l.page === p.page && Math.abs(mid - (l.y0 + l.y1) / 2) < 0.5 * Math.min(l.y1 - l.y0, p.y1 - p.y0)
        && p.x0 > l.x1 - 3) {
      const gap = p.x0 - l.x1;
      if (gap > 0.2 * Math.max(p.y1 - p.y0, l.y1 - l.y0) && !/\s$/.test(l.text) && !/^\s/.test(p.text)) l.text += " ";
      l.text += p.text;
      l.x1 = Math.max(l.x1, p.x1); l.y0 = Math.min(l.y0, p.y0); l.y1 = Math.max(l.y1, p.y1);
      l.pieces.push(p);
    } else {
      lines.push({ page: p.page, text: p.text, x0: p.x0, x1: p.x1, y0: p.y0, y1: p.y1, pieces: [p] });
    }
  }
  for (const l of lines) l.text = l.text.trim();
  return lines.filter((l) => l.text);
}

/** Lines → text for pasting: a paragraph's lines joined, hyphenation undone; a line that ends
 *  short of its neighbours keeps its break, and a clearly bigger gap becomes a blank line. */
function reflow(lines) {
  if (!lines.length) return "";
  const same = (a, b) => a.page === b.page && b.y0 > a.y0 && Math.max(a.x0, b.x0) < Math.min(a.x1, b.x1);
  const pitches = [];
  for (let k = 1; k < lines.length; k++) if (same(lines[k - 1], lines[k])) pitches.push(lines[k].y0 - lines[k - 1].y0);
  const pitch = median(pitches);
  let out = lines[0].text;
  for (let k = 1; k < lines.length; k++) {
    const a = lines[k - 1], b = lines[k];
    if (same(a, b)) {
      if (pitch && b.y0 - a.y0 > pitch * 1.45) { out += "\n\n" + b.text; continue; }
      let edge = b.x1;
      if (k >= 2 && same(lines[k - 2], a)) edge = Math.max(edge, lines[k - 2].x1);
      if (a.x1 < edge - 14) { out += "\n" + b.text; continue; }
    }
    if (/\p{L}-$/u.test(out) && /^\p{Ll}/u.test(b.text)) out = out.slice(0, -1);
    else out += " ";
    out += b.text;
  }
  return out;
}

let selectAllMode = false;
document.addEventListener("selectionchange", () => { if (getSelection().isCollapsed) selectAllMode = false; });

async function allText() {
  // every page, from the PDF's text (the text layer only exists for pages that were drawn)
  const p = S.pane, lines = [];
  for (let i = 0; i < p.count; i++) {
    const t = await p.text(i);
    const pieces = t.starts.filter(([, it]) => it.str.trim()).map(([, it]) => {
      const fh = Math.hypot(it.transform[2], it.transform[3]) || 10;
      const x0 = it.transform[4] - t.view[0], base = t.view[3] - it.transform[5];
      return { page: i, text: it.str, x0, x1: x0 + it.width, y0: base - fh * 0.8, y1: base + fh * 0.2 };
    });
    lines.push(...groupLines(pieces));
  }
  return reflow(lines);
}

// capture phase: PDF.js's text layer has its own copy handler that would stop this one
document.addEventListener("copy", (e) => {
  if (document.activeElement === $("#search")) return;
  if (selectAllMode) {
    e.preventDefault(); e.stopImmediatePropagation();
    allText().then((t) => { window.__lastCopy = t; navigator.clipboard.writeText(t); });
    return;
  }
  const lines = selectedLines();
  if (!lines) return;
  e.preventDefault();
  e.stopImmediatePropagation();
  const text = reflow(lines);
  e.clipboardData.setData("text/plain", text);
  window.__lastCopy = text; // for tests
}, true);

function copyRaw() {
  const lines = selectedLines();
  if (lines) navigator.clipboard.writeText(lines.map((l) => l.text).join("\n"));
}

function selectAll() {
  if (!S.pane) return;
  getSelection().selectAllChildren(S.pane.viewerEl);
  selectAllMode = true;
}

// MARK: - highlights

async function loadHighlights() {
  try {
    const res = await fetch(api(`/api/${docId}/highlights`), { cache: "no-store" });
    const d = await res.json();
    S.highlights = Array.isArray(d.highlights) ? d.highlights : [];
  } catch { S.highlights = []; }
}

let saveHlTimer;
function saveHighlights() {
  clearTimeout(saveHlTimer);
  saveHlTimer = setTimeout(() => {
    const clean = S.highlights.map(({ pending, approx, ...rest }) => rest);
    fetch(api(`/api/${docId}/highlights`), {
      method: "PUT", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ pdf: S.path, highlights: clean }),
    }).catch(() => banner("Not connected to Neovim: highlights not saved."));
  }, 250);
}

/** One rectangle per line, all the same height for the same font size (so no text pokes out). */
function bandRects(lines) {
  const hs = lines.map((l) => l.y1 - l.y0);
  const typical = median(hs);
  return lines.map((l) => {
    const hh = Math.min(l.y1 - l.y0, typical * 1.25);
    const mid = (l.y0 + l.y1) / 2;
    return [l.x0 - 0.5, mid - hh / 2 - 0.6, l.x1 - l.x0 + 1, hh + 1.2];
  });
}

function highlightSelection(color = S.hlColor) {
  const lines = selectedLines();
  if (!lines || !lines.length) return;
  const byPage = new Map();
  for (const l of lines) { if (!byPage.has(l.page)) byPage.set(l.page, []); byPage.get(l.page).push(l); }
  const added = [];
  for (const [page, ls] of byPage) {
    added.push({
      id: crypto.randomUUID(), text: reflow(ls), raw: ls.map((l) => l.text).join(" "), page,
      rects: bandRects(ls), color, created: new Date().toISOString(),
    });
  }
  S.hlColor = color;
  store.set("hlColor", color);
  document.documentElement.style.setProperty("--hl-color", COLORS[color]);
  getSelection().removeAllRanges();
  addHighlights(added);
}

function addHighlights(list, undoable = true) {
  S.highlights.push(...list);
  S.highlights.sort((a, b) => a.page - b.page || a.rects[0][1] - b.rects[0][1]);
  if (undoable) S.undo.push(() => removeHighlights(list.map((x) => x.id), false));
  highlightsChanged(new Set(list.map((x) => x.page)));
}

function removeHighlights(ids, undoable = true) {
  const gone = S.highlights.filter((x) => ids.includes(x.id));
  S.highlights = S.highlights.filter((x) => !ids.includes(x.id));
  if (undoable) S.undo.push(() => addHighlights(gone, false));
  highlightsChanged(new Set(gone.map((x) => x.page)));
}

function recolor(id, color) {
  const x = S.highlights.find((y) => y.id === id);
  if (!x) return;
  const before = x.color;
  x.color = color;
  S.undo.push(() => recolor(id, before));
  highlightsChanged(new Set([x.page]));
}

function highlightsChanged(pages) {
  saveHighlights();
  if (S.pane) for (const i of pages ?? S.pane.viewer._pages.keys()) drawHighlights(S.pane, i);
  buildHighlightList();
}

function drawHighlights(pane, i) {
  const v = pane.page(i);
  if (!v?.div) return;
  let layer = v.div.querySelector(":scope > .hlLayer");
  if (!layer) {
    layer = h("div", "hlLayer");
    const cw = v.div.querySelector(":scope > .canvasWrapper");
    if (cw) cw.after(layer); else v.div.prepend(layer);
  }
  layer.replaceChildren();
  const [x0, y0, x1, y1] = (v.pdfPage?.view ?? v.viewport.viewBox);
  const W = x1 - x0, H = y1 - y0;
  for (const hl of S.highlights) {
    if (hl.page !== i || hl.pending) continue;
    for (const [x, y, w, hh] of hl.rects) {
      const d = h("div", hl.lost ? "lost" : "");
      Object.assign(d.style, { left: `${(x / W) * 100}%`, top: `${(y / H) * 100}%`, width: `${(w / W) * 100}%`,
        height: `${(hh / H) * 100}%`, background: COLORS[hl.color] || COLORS.yellow });
      d.dataset.id = hl.id;
      layer.append(d);
    }
  }
}

/** After a recompile: find each highlight's text again (nearest to where it was). The page is
 *  found from the PDF's text; the exact rectangles once that page's text layer is drawn. */
async function resolveHighlights() {
  if (!S.pane) return;
  const p = S.pane;
  for (const hl of S.highlights) {
    const query = normalize(hl.raw || hl.text).trim();
    let found = null;
    const order = [...Array(p.count).keys()].sort((a, b) => Math.abs(a - hl.page) - Math.abs(b - hl.page));
    for (const i of order) {
      const t = await p.text(i);
      if (p !== S.pane) return; // another reload started
      if (t.norm.includes(query)) { found = { page: i, query }; break; }
      const words = query.split(" ");
      for (const n of [6, 4]) {
        if (words.length <= n) continue;
        const prefix = words.slice(0, n).join(" ");
        if (t.norm.includes(prefix)) { found = { page: i, query: prefix, length: query.length }; break; }
      }
      if (found) break;
    }
    if (found) {
      hl.lost = false;
      hl.approx = found;
      if (found.page !== hl.page) { hl.page = found.page; }
      hl.pending = true;
    } else {
      hl.lost = true;
      hl.pending = false;
    }
  }
  for (let i = 0; i < p.count; i++) {
    const v = p.page(i);
    if (v.textLayer?.div?.childElementCount) placePending(p, i); else drawHighlights(p, i);
  }
  buildHighlightList();
}

/** Text layer of page i is ready: turn pending highlights on it into exact rectangles. */
function placePending(pane, i) {
  if (pane !== S.pane) return;
  const pend = S.highlights.filter((x) => x.pending && x.page === i);
  if (!pend.length) return drawHighlights(pane, i);
  const v = pane.page(i);
  const layer = v.textLayer?.div;
  if (!layer) return;
  // the layer's text, normalised like Pane.text(), with a map back to the DOM
  const nodes = [];
  const walker = document.createTreeWalker(layer, NodeFilter.SHOW_TEXT);
  let str = "", map = [], prevSpan = null;
  for (let n = walker.nextNode(); n; n = walker.nextNode()) {
    const span = n.parentElement;
    if (prevSpan && span !== prevSpan && !/\s$/.test(str)) {
      const a = prevSpan.getBoundingClientRect(), b = span.getBoundingClientRect();
      if (Math.abs(a.top + a.height / 2 - (b.top + b.height / 2)) > Math.min(a.height, b.height) / 2) {
        str += " "; map.push(null); // line break
      }
    }
    for (let k = 0; k < n.length; k++) {
      const c = n.data[k];
      if (/\s/.test(c)) { if (!/\s$/.test(str)) { str += " "; map.push([n, k]); } }
      else { str += c; map.push([n, k]); }
    }
    nodes.push(n);
    prevSpan = span;
  }
  const g = pane.geom(i);
  const pr = v.div.getBoundingClientRect();
  for (const hl of pend) {
    const q = hl.approx.query;
    const occ = [];
    for (let at = str.indexOf(q); at >= 0; at = str.indexOf(q, at + 1)) occ.push(at);
    let bestRects = null, bestD = Infinity;
    for (const at of occ) {
      const end = Math.min(str.length, at + (hl.approx.length || q.length)) - 1;
      let a = at, b = end;
      while (a <= b && !map[a]) a++;
      while (b >= a && !map[b]) b--;
      if (a > b) continue;
      const r = document.createRange();
      r.setStart(map[a][0], map[a][1]);
      r.setEnd(map[b][0], map[b][1] + 1);
      const pieces = [];
      for (const n of nodes) {
        if (!r.intersectsNode(n)) continue;
        const rr = document.createRange();
        rr.setStart(n, n === r.startContainer ? r.startOffset : 0);
        rr.setEnd(n, n === r.endContainer ? r.endOffset : n.length);
        const rect = rr.getBoundingClientRect();
        if (rect.width < 0.5) continue;
        pieces.push({ page: i, text: rr.toString(), x0: (rect.left - pr.left) / g.k, x1: (rect.right - pr.left) / g.k,
          y0: (rect.top - pr.top) / g.k, y1: (rect.bottom - pr.top) / g.k });
      }
      const rects = bandRects(groupLines(pieces));
      if (!rects.length) continue;
      const old = hl.rects[0] || [0, 0];
      const dd = Math.hypot(rects[0][0] - old[0], rects[0][1] - old[1]);
      if (dd < bestD) { bestD = dd; bestRects = rects; }
    }
    if (bestRects) { hl.rects = bestRects; hl.lost = false; } else { hl.lost = true; }
    hl.pending = false;
    delete hl.approx;
  }
  drawHighlights(pane, i);
  saveHighlights();
  buildHighlightList();
}

function highlightAt(cx, cy) {
  for (const el of document.elementsFromPoint(cx, cy)) if (el.parentElement?.classList.contains("hlLayer")) return el.dataset.id;
  // the highlight layer does not take clicks: test the rectangles
  const hit = S.pane?.hit(cx, cy);
  if (!hit) return null;
  const x = S.highlights.findLast((y) => y.page === hit.i && y.rects.some(([rx, ry, rw, rh]) =>
    hit.x >= rx && hit.x <= rx + rw && hit.y >= ry && hit.y <= ry + rh));
  return x?.id ?? null;
}

function buildHighlightList() {
  const list = $("#hlList");
  list.replaceChildren();
  if (!S.highlights.length) {
    list.append(h("div", "empty", "No highlights yet.\n\nSelect text, then press H (or right-click → Highlight)."));
    list.firstChild.style.whiteSpace = "pre-line";
  }
  for (const x of S.highlights) {
    const it = h("div", "hlItem" + (x.lost ? " lost" : ""));
    const dot = h("span", "dot");
    dot.style.background = COLORS[x.color];
    const body = h("div");
    body.append(h("div", "txt", x.text), h("div", "pg", `p. ${x.page + 1}${x.lost ? " · not found" : ""}`));
    it.append(dot, body);
    it.title = x.text;
    it.onclick = () => showHighlight(x);
    it.oncontextmenu = (e) => { e.preventDefault(); openMenu(e.clientX, e.clientY, highlightMenu(x.id)); };
    list.append(it);
  }
  $("#copyAllHl").hidden = !S.highlights.length;
}

function showHighlight(x) {
  const p = S.pane;
  if (!p || x.page >= p.count) return;
  pushHistory();
  const g = p.geom(x.page);
  const [rx, ry] = x.rects[0] || [0, 0];
  const top = pageTop(p, x.page) + ry * g.k;
  if (top < p.el.scrollTop || top > p.el.scrollTop + p.el.clientHeight - 40) p.el.scrollTop = top - p.el.clientHeight * 0.4;
  const ys = x.rects.map((r) => r[1]), ye = x.rects.map((r) => r[1] + r[3]);
  const xs = x.rects.map((r) => r[0]), xe = x.rects.map((r) => r[0] + r[2]);
  flashRect(p, x.page, [Math.min(...xs) - 2, Math.min(...ys) - 2, Math.max(...xe) - Math.min(...xs) + 4, Math.max(...ye) - Math.min(...ys) + 4]);
}

function copyAllHighlights() {
  navigator.clipboard.writeText(S.highlights.map((x) => `• ${x.text} (p. ${x.page + 1})`).join("\n"));
}

// MARK: - search

let searchTimer;
function find(q, { again = false, previous = false, quiet = false } = {}) {
  S.query = q;
  if (!S.pane) return;
  if (!q) { clearSearch(); return; }
  const before = quiet ? [S.pane.el.scrollTop, S.pane.el.scrollLeft] : null;
  S.pane.bus.dispatch("find", {
    source: null, type: again ? "again" : "", query: q, caseSensitive: false, entireWord: false,
    highlightAll: true, findPrevious: previous, matchDiacritics: false,
  });
  if (before) { // after a recompile: mark the matches, but don't move the page
    const keep = () => { S.pane.el.scrollTop = before[0]; S.pane.el.scrollLeft = before[1]; };
    S.pane.bus.on("updatefindcontrolstate", keep, { once: true });
    setTimeout(keep, 300);
  }
}

function clearSearch() {
  S.query = "";
  $("#searchCount").textContent = "";
  S.pane?.bus.dispatch("findbarclose", { source: null });
}

function showCount({ current, total }) {
  $("#searchCount").textContent = total ? `${current} of ${total}` : (S.query ? "no matches" : "");
}

const searchEl = $("#search");
searchEl.addEventListener("input", () => {
  clearTimeout(searchTimer);
  searchTimer = setTimeout(() => find(searchEl.value.trim()), 150);
});
searchEl.addEventListener("keydown", (e) => {
  if (e.key === "Enter") {
    e.preventDefault();
    clearTimeout(searchTimer);
    const q = searchEl.value.trim();
    if (q !== S.query) find(q); else find(q, { again: true, previous: e.shiftKey });
  } else if (e.key === "Escape") {
    e.preventDefault();
    searchEl.value = "";
    clearSearch();
    S.pane?.el.focus({ preventScroll: true });
  }
});

function focusSearch() {
  const sel = getSelection().toString().trim();
  if (sel && sel.length < 80 && !sel.includes("\n") && !S.query) { searchEl.value = sel; find(sel); }
  searchEl.focus();
  searchEl.select();
}

// MARK: - sidebar

function showSidebar(on, tab) {
  const sb = $("#sidebar");
  if (tab) setTab(tab);
  sb.hidden = !on;
  store.set("sidebar", on);
  $("#btnSidebar").classList.toggle("on", on);
  if (on && !$("#tab-pages").hidden) buildThumbs();
  if (S.pane?.viewer.currentScaleValue === "page-width") {
    const s = spot();
    requestAnimationFrame(() => { setScale("page-width"); goSpot(s); });
  }
}

function setTab(tab) {
  for (const b of document.querySelectorAll("#sidebar .tabs button")) b.classList.toggle("active", b.dataset.tab === tab);
  for (const t of ["contents", "pages", "highlights"]) $(`#tab-${t}`).hidden = t !== tab;
  store.set("sidebarTab", tab);
  if (tab === "pages") buildThumbs();
}

async function buildOutline() {
  const box = $("#tab-contents");
  const p = S.pane;
  const outline = await p.doc.getOutline();
  if (p !== S.pane) return;
  box.replaceChildren();
  if (!outline?.length) {
    const e = h("div", "empty", "No table of contents.\n\nIt comes from the PDF's bookmarks: add \\usepackage{hyperref} to get one.");
    e.style.whiteSpace = "pre-line";
    return box.append(e);
  }
  const pageOf = async (dest) => {
    try {
      const d = typeof dest === "string" ? await p.doc.getDestination(dest) : dest;
      if (!d) return "";
      return typeof d[0] === "object" ? (await p.doc.getPageIndex(d[0])) + 1 : d[0] + 1;
    } catch { return ""; }
  };
  const build = (items) => {
    const ul = h("ul", "toc");
    for (const it of items) {
      const li = h("li");
      const a = h("a");
      const t = h("span", "t", it.title), pg = h("span", "p");
      a.append(t, pg);
      a.title = it.title;
      a.onclick = () => { if (it.dest) S.pane.link.goToDestination(it.dest); else if (it.url) open(it.url, "_blank"); };
      if (it.dest) pageOf(it.dest).then((n) => { pg.textContent = n; });
      li.append(a);
      if (it.items?.length) li.append(build(it.items));
      ul.append(li);
    }
    return ul;
  };
  box.append(build(outline));
}

let thumbObserver;
function buildThumbs() {
  const box = $("#tab-pages");
  const p = S.pane;
  if (!p || $("#sidebar").hidden) return;
  if (box.dataset.doc === String(S.version) && box.childElementCount === p.count) return;
  box.dataset.doc = String(S.version);
  box.replaceChildren();
  thumbObserver?.disconnect();
  thumbObserver = new IntersectionObserver((entries) => {
    for (const e of entries) if (e.isIntersecting) renderThumb(e.target);
  }, { root: box, rootMargin: "300px" });
  for (let i = 0; i < p.count; i++) {
    const t = h("div", "thumb");
    t.dataset.i = i;
    const g = p.geom(i);
    const ph = h("div", "ph");
    ph.style.height = `${(140 * g.h) / g.w}px`;
    t.append(ph, h("div", "n", String(i + 1)));
    t.onclick = () => goToPage(i);
    t.classList.toggle("current", i === currentPage());
    box.append(t);
    thumbObserver.observe(t);
  }
}

async function renderThumb(t) {
  if (t.dataset.done) return;
  t.dataset.done = "1";
  const p = S.pane, i = +t.dataset.i;
  const page = await p.doc.getPage(i + 1);
  const vp = page.getViewport({ scale: (140 * 2) / page.view[2] });
  const c = document.createElement("canvas");
  c.width = vp.width; c.height = vp.height;
  await page.render({ canvas: c, canvasContext: c.getContext("2d"), viewport: vp }).promise;
  t.querySelector(".ph")?.replaceWith(c);
}

// MARK: - presentation

let presentState = null;
async function present() {
  if (!S.pane || presentState) return;
  const v = S.pane.viewer;
  presentState = { scale: v.currentScaleValue, spread: v.spreadMode, scroll: v.scrollMode, page: v.currentPageNumber };
  document.body.classList.add("present");
  try { await document.documentElement.requestFullscreen(); } catch {}
  v.spreadMode = pv.SpreadMode.NONE;
  v.scrollMode = pv.ScrollMode.PAGE;
  v.currentScaleValue = "page-fit";
  v.currentPageNumber = presentState.page;
}
function endPresent() {
  if (!presentState) return;
  const v = S.pane.viewer, page = v.currentPageNumber;
  document.body.classList.remove("present");
  $("#blackout").hidden = true;
  v.scrollMode = presentState.scroll;
  v.spreadMode = presentState.spread;
  v.currentScaleValue = presentState.scale;
  presentState = null;
  goToPage(page - 1, false);
  if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
}
document.addEventListener("fullscreenchange", () => { if (!document.fullscreenElement) endPresent(); });
addEventListener("resize", () => { if (presentState) S.pane.viewer.currentScaleValue = "page-fit"; });

// MARK: - menus

function openMenu(x, y, items) {
  const m = $("#menu");
  m.replaceChildren();
  for (const it of items) {
    if (it === "-") { m.append(h("div", "sep")); continue; }
    if (it.swatches) {
      const row = h("div", "swatches");
      for (const c of Object.keys(COLORS)) {
        const s = h("span", "swatch" + (c === it.current ? " on" : ""));
        s.style.background = COLORS[c];
        s.title = c[0].toUpperCase() + c.slice(1);
        s.onclick = () => { closeMenus(); it.pick(c); };
        row.append(s);
      }
      m.append(row);
      continue;
    }
    const e = h("div", "item");
    if (it.dot) { const d = h("span", "dot"); d.style.background = it.dot; e.append(d); }
    e.append(h("span", null, it.label));
    if (it.key) e.append(h("span", "k", it.key));
    e.onclick = () => { closeMenus(); it.run(); };
    m.append(e);
  }
  m.hidden = false;
  const r = m.getBoundingClientRect();
  m.style.left = `${Math.min(x, innerWidth - r.width - 6)}px`;
  m.style.top = `${Math.min(y, innerHeight - r.height - 6)}px`;
}
function closeMenus() { $("#menu").hidden = true; $("#colorPop").hidden = true; }
addEventListener("mousedown", (e) => { if (!e.target.closest(".menu")) closeMenus(); }, true);
addEventListener("blur", closeMenus);

function highlightMenu(id) {
  const x = S.highlights.find((y) => y.id === id);
  return [
    { label: "Copy Highlighted Text", run: () => navigator.clipboard.writeText(x.text) },
    { swatches: true, current: x.color, pick: (c) => recolor(id, c) },
    { label: "Remove Highlight", run: () => removeHighlights([id]) },
  ];
}

function contextMenu(e) {
  const items = [];
  const sel = getSelection().toString().trim();
  if (sel) {
    const short = sel.split("\n")[0].slice(0, 24) + (sel.length > 24 ? "…" : "");
    items.push(
      { label: "Copy", key: "Ctrl+C", run: () => document.execCommand("copy") },
      { label: "Copy with Line Breaks", run: copyRaw },
      { swatches: true, current: S.hlColor, pick: (c) => highlightSelection(c) },
      { label: `Highlight`, key: "H", dot: COLORS[S.hlColor], run: () => highlightSelection() },
      "-",
      { label: `Find “${short}”`, run: () => { searchEl.value = sel.replace(/\s+/g, " "); find(searchEl.value); } },
      "-",
    );
  } else {
    const id = highlightAt(e.clientX, e.clientY);
    if (id) items.push(...highlightMenu(id), "-");
  }
  if (S.pane?.hit(e.clientX, e.clientY)) items.push({ label: "Jump to Source", key: "double-click", run: () => inverse(e.clientX, e.clientY) });
  items.push(
    { label: "Select All", key: "Ctrl+A", run: selectAll },
    { label: S.dark ? "Light Pages" : "Dark Pages", key: "I", run: () => setDark(!S.dark) },
    { label: $("#sidebar").hidden ? "Show Sidebar" : "Hide Sidebar", key: "S", run: () => showSidebar($("#sidebar").hidden) },
    { label: "Open PDF (print, save)", key: "Ctrl+P", run: openRawPDF },
  );
  openMenu(e.clientX, e.clientY, items);
}

function openRawPDF() { open(api(`/pdf/${docId}`), "_blank"); }

// MARK: - mouse

const stage = $("#stage");
stage.addEventListener("mousedown", (e) => {
  if (e.button !== 0 || presentState) return;
  if (e.detail >= 2 && !e.altKey) e.preventDefault(); // double-click jumps to the source, it does not select a word
}, true);
stage.addEventListener("dblclick", (e) => {
  if (presentState || e.altKey || e.target.closest(".annotationLayer a")) return;
  getSelection().removeAllRanges();
  inverse(e.clientX, e.clientY);
});
stage.addEventListener("click", (e) => {
  if (presentState) { e.detail === 1 && (e.shiftKey ? S.pane.viewer.previousPage() : S.pane.viewer.nextPage()); return; }
  if ((e.ctrlKey || e.metaKey) && e.button === 0 && !e.target.closest(".annotationLayer a")) { e.preventDefault(); inverse(e.clientX, e.clientY); }
});
stage.addEventListener("contextmenu", (e) => {
  if (presentState) { e.preventDefault(); S.pane.viewer.previousPage(); return; }
  e.preventDefault();
  contextMenu(e);
});
stage.addEventListener("wheel", (e) => {
  if (!(e.ctrlKey || e.metaKey) || !S.pane) return; // pinch / Ctrl+wheel: zoom the pages, not the window
  e.preventDefault();
  zoom(Math.exp(-e.deltaY * 0.01));
}, { passive: false });

// MARK: - keys

function onKey(e) {
  if (e.target === searchEl || e.isComposing) return;
  if (!$("#help").hidden) { if (e.key === "Escape" || e.key === "?") $("#help").hidden = true; e.preventDefault(); return; }
  const mod = e.ctrlKey || e.metaKey;
  const pageH = (S.pane?.el.clientHeight ?? 600) * 0.9;

  if (presentState) {
    const v = S.pane.viewer;
    if (["ArrowRight", "ArrowDown", "PageDown", " ", "j", "l", "n", "Enter"].includes(e.key)) { e.shiftKey && e.key === " " ? v.previousPage() : v.nextPage(); $("#blackout").hidden = true; }
    else if (["ArrowLeft", "ArrowUp", "PageUp", "Backspace", "k", "h", "p"].includes(e.key)) { v.previousPage(); $("#blackout").hidden = true; }
    else if (e.key === "Home" || e.key === "g") v.currentPageNumber = 1;
    else if (e.key === "End" || e.key === "G") v.currentPageNumber = v.pagesCount;
    else if (e.key === "b" || e.key === ".") $("#blackout").hidden = !$("#blackout").hidden;
    else if (e.key === "Escape" || e.key === "q") endPresent();
    else return;
    e.preventDefault();
    return;
  }

  if (mod) {
    const k = e.key.toLowerCase();
    if (k === "f") focusSearch();
    else if (k === "g") find(S.query, { again: true, previous: e.shiftKey });
    else if (k === "a") selectAll();
    else if (k === "z") S.undo.pop()?.();
    else if (k === "=" || k === "+") zoom(1.2);
    else if (k === "-") zoom(1 / 1.2);
    else if (k === "0") setScale("page-width");
    else if (k === "p") openRawPDF();
    else if (k === "o" && e.ctrlKey) goBack();
    else if (k === "i" && e.ctrlKey) goForward();
    else if (k === "[") goBack();
    else if (k === "]") goForward();
    else return;
    e.preventDefault();
    return;
  }
  if (e.altKey && e.key === "ArrowLeft") { goBack(); e.preventDefault(); return; }
  if (e.altKey && e.key === "ArrowRight") { goForward(); e.preventDefault(); return; }

  if (e.key === "Escape") {
    S.count = "";
    if (!getSelection().isCollapsed) getSelection().removeAllRanges();
    else if (S.query) { searchEl.value = ""; clearSearch(); }
    closeMenus();
    e.preventDefault();
    return;
  }
  if (/^[0-9]$/.test(e.key) && !(e.key === "0" && !S.count)) { S.count += e.key; e.preventDefault(); return; }
  const n = S.count ? parseInt(S.count, 10) : null;
  S.count = "";
  const rep = n ?? 1;
  const step = store.get(`twoUp.${docId}`, false) ? 2 : 1;
  switch (e.key) {
    case "j": case "ArrowDown": scrollBy(60 * rep); break;
    case "k": case "ArrowUp": scrollBy(-60 * rep); break;
    case " ": scrollBy(e.shiftKey ? -pageH : pageH); break;
    case "d": case "PageDown": scrollBy(pageH); break;
    case "u": case "PageUp": scrollBy(-pageH); break;
    case "J": case "L": case "ArrowRight": goToPage(currentPage() + rep * step, false); break;
    case "K": case "H": case "ArrowLeft": goToPage(currentPage() - rep * step, false); break;
    case "g": case "Home": n ? goToPage(n - 1) : (pushHistory(), S.pane.el.scrollTop = 0); break;
    case "G": case "End": n ? goToPage(n - 1) : (pushHistory(), S.pane.el.scrollTop = S.pane.el.scrollHeight); break;
    case "+": case "=": zoom(1.2); break;
    case "-": case "_": zoom(1 / 1.2); break;
    case "0": case "w": setScale("page-width"); break;
    case "f": setScale("page-fit"); goToPage(currentPage(), false); break;
    case "/": focusSearch(); break;
    case "n": find(S.query, { again: true }); break;
    case "N": find(S.query, { again: true, previous: true }); break;
    case "h": highlightSelection(); break;
    case "y": document.execCommand("copy"); break;
    case "i": setDark(!S.dark); break;
    case "s": showSidebar($("#sidebar").hidden); break;
    case "t": toggleTwoUp(); break;
    case "p": present(); break;
    case "?": $("#help").hidden = false; break;
    default: return;
  }
  e.preventDefault();
}
addEventListener("keydown", onKey);
$("#help").addEventListener("click", () => { $("#help").hidden = true; });

// MARK: - toolbar

$("#btnSidebar").onclick = () => showSidebar($("#sidebar").hidden);
$("#btnZoomIn").onclick = () => zoom(1.2);
$("#btnZoomOut").onclick = () => zoom(1 / 1.2);
$("#btnDark").onclick = () => setDark(!S.dark);
$("#btnHighlight").onmousedown = (e) => e.preventDefault(); // keep the selection
$("#btnHighlight").onclick = () => highlightSelection();
$("#btnHlColor").onmousedown = (e) => e.preventDefault();
$("#btnHlColor").onclick = (e) => {
  const r = e.currentTarget.getBoundingClientRect();
  openMenu(r.left - 60, r.bottom + 4, [
    { swatches: true, current: S.hlColor, pick: (c) => (getSelection().isCollapsed ? setHlColor(c) : highlightSelection(c)) },
    "-",
    { label: "Show Highlights", run: () => showSidebar(true, "highlights") },
    { label: "Copy All Highlights", run: copyAllHighlights },
  ]);
};
function setHlColor(c) { S.hlColor = c; store.set("hlColor", c); document.documentElement.style.setProperty("--hl-color", COLORS[c]); }
for (const b of document.querySelectorAll("#sidebar .tabs button")) b.onclick = () => setTab(b.dataset.tab);
$("#copyAllHl").onclick = copyAllHighlights;

// MARK: - start

setDark(S.dark);
setHlColor(S.hlColor);
setTab(store.get("sidebarTab", "contents"));
showSidebar(store.get("sidebar", false));
await loadHighlights();
buildHighlightList();
connect();

// test hooks (used by texvim's automated checks)
window.__texview = { S, find, highlightSelection, selectedLines, reflow, allText, inverse, forward, load, contentBlock };
