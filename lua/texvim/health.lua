-- :checkhealth texvim — is everything texvim needs on this machine?
local M = {}

local function exe(name)
  local p = vim.fn.exepath(name)
  return p ~= "" and p or nil
end

function M.check()
  local h = vim.health
  local is_win, is_mac = vim.fn.has("win32") == 1, vim.fn.has("mac") == 1

  h.start("texvim: basics")
  if vim.fn.has("nvim-0.11") == 1 then h.ok("Neovim " .. tostring(vim.version()))
  else h.error("Neovim 0.11 or newer is needed (you have " .. tostring(vim.version()) .. ")") end
  if exe("git") then h.ok("git (installs plugins)") else h.error("git not found: plugins cannot be installed") end
  h.info("config: " .. vim.fn.stdpath("config"))

  h.start("texvim: LaTeX")
  local install = is_win and "install TeX Live (https://tug.org/texlive/windows.html) or MiKTeX"
    or is_mac and "install MacTeX (https://tug.org/mactex/)"
    or "install TeX Live (e.g. `sudo apt install texlive-full`, or https://tug.org/texlive/)"
  for _, t in ipairs({ "latexmk", "pdflatex", "synctex" }) do
    if exe(t) then h.ok(t .. ": " .. exe(t)) else h.error(t .. " not found: " .. install) end
  end
  if exe("latexmk") and not exe("perl") then
    h.error("perl not found: latexmk needs it (TeX Live includes it; with MiKTeX install Strawberry Perl)")
  end
  for _, t in ipairs({ "biber", "lualatex", "xelatex" }) do
    if exe(t) then h.ok(t) else h.warn(t .. " not found (only needed by documents that use it)") end
  end
  for _, t in ipairs({ "texcount", "chktex" }) do
    if exe(t) then h.ok(t) else h.info(t .. " not found: word count / lint are skipped") end
  end

  h.start("texvim: PDF viewer")
  local viewer = require("texvim.viewer")
  if viewer.backend() == "texview" then
    if vim.fn.executable(viewer.exe) == 1 then h.ok("TexView (native macOS app) is built")
    elseif exe("swiftc") then h.ok("TexView builds itself on first use (swiftc found)")
    else h.warn("swiftc not found: run `xcode-select --install`, or use the web viewer (vim.g.texvim_viewer = 'web')") end
  else
    h.ok("TexView Web: served by Neovim, shown in your browser")
    local web = require("texvim.web")
    if web.port then h.info("listening on http://127.0.0.1:" .. web.port) end
    local pdfjs = vim.fn.stdpath("config") .. "/viewer/web/pdfjs/pdf.min.mjs"
    if vim.fn.filereadable(pdfjs) == 1 then h.ok("PDF.js is bundled") else h.error("viewer/web/pdfjs is missing: re-download texvim") end
    local browsers = is_win and { "msedge", "chrome" } or is_mac and {} or
      { "chromium", "chromium-browser", "google-chrome", "google-chrome-stable", "microsoft-edge", "brave-browser" }
    local app
    for _, b in ipairs(browsers) do app = app or exe(b) end
    if is_win and not app then
      for _, p in ipairs({ (vim.env["ProgramFiles(x86)"] or "") .. "/Microsoft/Edge/Application/msedge.exe",
        (vim.env.ProgramFiles or "") .. "/Microsoft/Edge/Application/msedge.exe" }) do
        if vim.fn.filereadable(p) == 1 then app = p end
      end
    end
    if vim.g.texview_browser then h.info("browser (vim.g.texview_browser): " .. vim.g.texview_browser)
    elseif app then h.ok("opens as an app window with " .. app)
    else h.info("opens in your default browser (Chrome, Edge or Chromium would give it a window of its own)") end
    if exe("synctex") then h.ok("SyncTeX: double-click in the PDF jumps to the source") end
  end

  h.start("texvim: optional extras")
  local cc
  for _, c in ipairs({ "cc", "gcc", "clang", "zig", "cl" }) do cc = cc or exe(c) end
  if cc then h.ok("C compiler for tree-sitter parsers: " .. cc)
  else h.info("no C compiler: tree-sitter parsers (Markdown, Lua... highlighting) are skipped" ..
    (is_win and " (`winget install zig.zig` adds one)" or "")) end
  local ok, img = pcall(function() return Snacks.image.supports_terminal() end)
  if ok and img then h.ok("terminal shows images: template previews are pictures")
  elseif exe("chafa") then h.ok("chafa: template previews as text art")
  elseif viewer.backend() ~= "texview" then
    h.info("template picker shows sources: use a terminal with images (WezTerm, kitty, Ghostty) or install chafa")
  end
  for _, t in ipairs({ "rg", "fd" }) do
    if exe(t) then h.ok(t) else h.info(t .. " not found: file search falls back to slower tools") end
  end
  h.info("grammar checking (ltex-ls-plus) and the other language servers are installed by :Mason")
end

return M
