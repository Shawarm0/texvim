-- Project templates (like Overleaf's "New Project" gallery).
-- Each template is a folder in templates/ with a main.tex (+ refs.bib, chapters/, ...).
-- preview.pdf (compiled sample) and preview.png (its picture, for the picker without the macOS
-- TexView) in a template folder are not copied into new projects.
local M = {}

M.dir = vim.fn.stdpath("config") .. "/templates"

-- The first page of :TexNew, in this order. `cat` in the list below is one of these names.
M.categories = {
  { name = "Lecture notes",       icon = "󰠮 ", desc = "Notes to take in a lecture or write up afterwards" },
  { name = "Study & revision",    icon = "󰂺 ", desc = "Study book, summaries, flashcards, cheat sheet" },
  { name = "Homework & exams",    icon = "󰏫 ", desc = "Problem sets, exams, lab reports, essays" },
  { name = "Papers & reports",    icon = "󰈙 ", desc = "Articles, theses, proposals, books" },
  { name = "Slides",              icon = "󰐨 ", desc = "Beamer presentations" },
  { name = "CV & letters",        icon = "󰀉 ", desc = "Résumé, CVs, cover letter, formal letter" },
  { name = "Posters & figures",   icon = "󰋩 ", desc = "Conference posters, standalone figures" },
  { name = "Other",               icon = "󰈔 ", desc = "Meeting minutes, invoice, blank document" },
}

-- cat: category · pages: page(s) of preview.pdf shown while browsing (e.g. "1" or "1,2")
M.list = {
  { cat = "Lecture notes", name = "notes", icon = "󰠮 ", pages = "1", desc = "Lecture notes · coloured definition / theorem / example boxes" },
  { cat = "Lecture notes", name = "cornell", icon = "󰠮 ", pages = "1", desc = "Cornell notes · cues on the left, notes on the right, summary" },
  { cat = "Lecture notes", name = "slide-notes", icon = "󰠮 ", pages = "1", desc = "Slide notes · each slide of a PDF beside your explanation" },
  { cat = "Lecture notes", name = "code-notes", icon = "󰠮 ", pages = "1", desc = "Programming notes · code, pseudocode, traces, complexity" },
  { cat = "Lecture notes", name = "margin-notes", icon = "󰠮 ", pages = "1", desc = "Margin notes · key words and questions beside the text" },
  { cat = "Lecture notes", name = "handout", icon = "󰠮 ", pages = "1", desc = "Tufte-style handout · side notes, margin figures" },
  { cat = "Study & revision", name = "textbook", icon = "󰂺 ", pages = "1,8", desc = "Textbook · explains each lecture in depth: definitions, examples, code and diagrams in steps, questions. Green and amber (distributed systems)" },
  { cat = "Study & revision", name = "problem-book", icon = "󰂺 ", pages = "1,5", desc = "Problem book · what goes wrong and what fixes it, practice, solutions, mock paper (distributed systems)" },
  { cat = "Study & revision", name = "study-book", icon = "󰂺 ", pages = "1,8", desc = "Study book · textbook design: lectures in depth, margin notes, exercises, index" },
  { cat = "Study & revision", name = "topic-sheet", icon = "󰠮 ", pages = "1", desc = "Topic summary · one topic on one page" },
  { cat = "Study & revision", name = "flashcards", icon = "󰠮 ", pages = "1,2", desc = "Flashcards · eight per page, answers on the back" },
  { cat = "Study & revision", name = "cheatsheet", icon = "󰠮 ", pages = "1", desc = "Cheat sheet · landscape, three columns of coloured boxes" },
  { cat = "Homework & exams", name = "homework", icon = "󰏫 ", pages = "1", desc = "Problem set · problem & solution boxes, Charter font" },
  { cat = "Homework & exams", name = "exam", icon = "󰏫 ", pages = "1", desc = "Exam / quiz · points, grading table, answer-key toggle" },
  { cat = "Homework & exams", name = "lab-report", icon = "󰂖 ", pages = "1", desc = "Lab report · details box, siunitx table, fitted plot" },
  { cat = "Homework & exams", name = "essay", icon = "󰈙 ", pages = "1", desc = "University essay · EB Garamond, Harvard references, word count" },
  { cat = "Papers & reports", name = "article", icon = "󰈙 ", pages = "1", desc = "Journal-style article · Palatino, bibliography, cross-refs" },
  { cat = "Papers & reports", name = "preprint", icon = "󰈙 ", pages = "1", desc = "arXiv-style preprint · Cochineal + Source Sans, custom title" },
  { cat = "Papers & reports", name = "conference", icon = "󰈙 ", pages = "1", desc = "IEEE conference paper · two columns, algorithm, plot" },
  { cat = "Papers & reports", name = "report", icon = "󰑴 ", pages = "1", desc = "Thesis / dissertation · title page, chapters, front matter" },
  { cat = "Papers & reports", name = "whitepaper", icon = "󰈙 ", pages = "1", desc = "Business whitepaper · full-bleed cover, key figures, chart" },
  { cat = "Papers & reports", name = "proposal", icon = "󰈙 ", pages = "1", desc = "Research proposal · aims, Gantt timeline, budget" },
  { cat = "Papers & reports", name = "book", icon = "󰂺 ", pages = "9", desc = "Novel / book · memoir 6×9, EB Garamond, drop caps" },
  { cat = "Slides", name = "presentation", icon = "󰐨 ", pages = "1,2", desc = "Beamer slides · modern Moloch theme, Fira Sans, 16:9" },
  { cat = "Slides", name = "slides-minimal", icon = "󰐨 ", pages = "1,3", desc = "Beamer slides · minimal light theme, Inter, progress bar" },
  { cat = "Slides", name = "slides-dark", icon = "󰐨 ", pages = "1,4", desc = "Beamer slides · dark tech theme, Plex Sans/Mono, code" },
  { cat = "CV & letters", name = "resume", icon = "󰀉 ", pages = "1", desc = "One-page résumé · dark sidebar, skill bars, icons" },
  { cat = "CV & letters", name = "cover-letter", icon = "󰇮 ", pages = "1", desc = "Cover letter · matches the résumé template" },
  { cat = "CV & letters", name = "cv", icon = "󰀉 ", pages = "1", desc = "Curriculum vitae · moderncv (banking style)" },
  { cat = "CV & letters", name = "academic-cv", icon = "󰀉 ", pages = "1", desc = "Academic CV · Crimson, publications, page x of y" },
  { cat = "CV & letters", name = "letter", icon = "󰇮 ", pages = "1", desc = "Formal letter · KOMA-Script" },
  { cat = "Posters & figures", name = "poster", icon = "󰋩 ", pages = "1", desc = "Conference poster · A0 landscape, three columns" },
  { cat = "Posters & figures", name = "poster-portrait", icon = "󰋩 ", pages = "1", desc = "Conference poster · A0 portrait, tcolorbox poster" },
  { cat = "Posters & figures", name = "standalone", icon = "󰄨 ", pages = "1", desc = "Standalone figure · TikZ / pgfplots, cropped PDF" },
  { cat = "Other", name = "minutes", icon = "󰠮 ", pages = "1", desc = "Meeting minutes · decisions, action items collected in a table" },
  { cat = "Other", name = "invoice", icon = "󰈙 ", pages = "1", desc = "Invoice · line items with automatic subtotal, VAT and total" },
  { cat = "Other", name = "blank", icon = "󰈔 ", pages = "1", desc = "Minimal article · nothing extra" },
}

local function get(name)
  for _, t in ipairs(M.list) do
    if t.name == name then return t end
  end
end

function M.names()
  return vim.tbl_map(function(t) return t.name end, M.list)
end

local settings = require("texvim.settings")

local function git_name()
  local ok, name = pcall(vim.fn.system, { "git", "config", "user.name" })
  if not ok or vim.v.shell_error ~= 0 then return "" end
  return vim.trim(name)
end

--- The name put into new documents: your texvim setting (:TexAuthor), else "Your Name".
local function author()
  local name = settings.get("author")
  if not name or vim.trim(name) == "" then name = "Your Name" end
  return name
end

--- Ask for your name the first time you create a project (suggesting git's user.name).
local function with_author(cb)
  if settings.get("author") then return cb() end
  vim.ui.input({ prompt = "Your name (goes into new documents; change it later with :TexAuthor): ", default = git_name() },
    function(name)
      if name == nil then return end -- cancelled
      settings.set("author", vim.trim(name) ~= "" and vim.trim(name) or "Your Name")
      cb()
    end)
end

local function is_absolute(path)
  return path:match("^[/~]") or path:match("^%a:[/\\]") or path:match("^[/\\][/\\]") or path:match("^%$")
end

--- A folder for a new project: absolute paths as given, names inside the projects folder.
local function resolve(dest)
  dest = vim.trim(dest)
  if not is_absolute(dest) then dest = settings.projects_dir() .. "/" .. dest end
  return vim.fs.normalize(vim.fn.fnamemodify(vim.fn.expand(dest), ":p")):gsub("/$", "")
end

local function fill(text, name)
  local full = name or author()
  local first, last = full:match("^(.-)%s+(%S+)$")
  local initials = ((first or full):sub(1, 1) .. (last or ""):sub(1, 1)):upper()
  local subs = { AUTHOR = full, FIRSTNAME = first or full, LASTNAME = last or "", INITIALS = initials }
  return (text:gsub("@(%u+)@", function(key) return subs[key] end))
end

local function read(path)
  local f = assert(io.open(path, "rb"))
  local data = f:read("*a")
  f:close()
  return data
end

local function write(path, data)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
  local f = assert(io.open(path, "wb"))
  f:write(data)
  f:close()
end

--- Create a project from a template.
---@param name string template name
---@param dest string destination folder (created if missing; must be empty). A plain name or
---  relative path goes inside the projects folder (:TexProjectsFolder).
---@param opts? { open?: boolean, author?: string }
function M.create(name, dest, opts)
  opts = opts or {}
  local tpl = get(name)
  if not tpl then
    vim.notify("Unknown template: " .. name, vim.log.levels.ERROR)
    return nil
  end
  local src = M.dir .. "/" .. name
  dest = resolve(dest)
  if vim.uv.fs_stat(dest) and vim.fn.empty(vim.fn.readdir(dest)) == 0 then
    vim.notify(dest .. " already exists and is not empty", vim.log.levels.ERROR)
    return nil
  end
  for rel, kind in vim.fs.dir(src, { depth = 10 }) do
    if kind == "file" and rel ~= "preview.pdf" and rel ~= "preview.png" then
      local data = read(src .. "/" .. rel)
      if rel:match("%.tex$") or rel:match("%.bib$") then data = fill(data, opts.author) end
      write(dest .. "/" .. rel, data)
    elseif kind == "directory" then
      vim.fn.mkdir(dest .. "/" .. rel, "p")
      -- matching folder in the aux dir, so \include{chapters/x} works without VimTeX
      -- having to create it (and print a message about it) on the first compile
      vim.fn.mkdir(dest .. "/.aux/" .. rel, "p")
    end
  end
  if opts.open ~= false then
    vim.cmd.cd(vim.fn.fnameescape(dest)) -- the project folder becomes the working directory
    vim.cmd.edit(vim.fn.fnameescape(dest .. "/main.tex"))
    vim.notify(("Created %s project in %s"):format(name, vim.fn.fnamemodify(dest, ":~")), vim.log.levels.INFO)
  end
  return dest
end

local function ask_folder(tpl)
  with_author(function()
    local base = settings.projects_dir()
    local name, n = tpl.name, 1
    while vim.uv.fs_stat(base .. "/" .. name) do
      n = n + 1
      name = tpl.name .. "-" .. n
    end
    vim.ui.input({ prompt = "Project folder (in " .. vim.fn.fnamemodify(base, ":~") .. "): ", default = name, completion = "dir" },
      function(folder)
        if folder and vim.trim(folder) ~= "" then M.create(tpl.name, folder) end
      end)
  end)
end

local function sample_pdf(tpl)
  return M.dir .. "/" .. tpl.name .. "/preview.pdf"
end

local function open_preview(tpl)
  local pdf = sample_pdf(tpl)
  if vim.fn.filereadable(pdf) == 0 then
    return vim.notify("No preview for " .. tpl.name, vim.log.levels.WARN)
  end
  require("texvim.viewer").open(pdf)
end

-- ── Page preview inside the picker ─────────────────────────────────────
-- * iTerm2: TexView renders the page(s) to a PNG that fills the preview box exactly, and we
--   draw it over the (empty) preview window with iTerm2's inline-image escape code.
-- * kitty, ghostty, wezterm: the real page through snacks.image.
-- * Anything else (e.g. Terminal.app): TexView draws the page with coloured Unicode blocks.

local art = {} ---@type table<string, string> rendered text art, by template/size
local show_source = false

local function cell_aspect()
  local ok, size = pcall(function() return Snacks.image.terminal.size() end)
  if ok and size and (size.cell_width or 0) > 0 then return size.cell_height / size.cell_width end
  return 2.1
end

local function is_iterm()
  return (vim.env.TERM_PROGRAM == "iTerm.app" or vim.env.LC_TERMINAL == "iTerm2")
    and not vim.env.TMUX and vim.api.nvim_ui_send ~= nil
end

local iterm = { shown = nil, cache = {} } -- shown: "row:col:w:h" of the image on screen

--- Remove an iTerm2 image from the screen (a full redraw clears it).
local function iterm_clear()
  if iterm.shown then
    iterm.shown = nil
    vim.schedule(function() vim.cmd("redraw!") end)
  end
end

local function window_bg(win)
  local group = (vim.wo[win].winhighlight or ""):match("Normal:([%w_]+)") or "NormalFloat"
  for _, name in ipairs({ group, "NormalFloat", "Normal" }) do
    local hl = vim.api.nvim_get_hl(0, { name = name, link = false })
    if hl.bg then return ("%06x"):format(hl.bg) end
  end
  return "000000"
end

--- `static`: a ready-made PNG to show (scaled to fit) instead of asking TexView to render one.
local function iterm_page(ctx, tpl, pdf, viewer, static)
  local win = ctx.win
  local buf = ctx.preview:scratch() -- empty buffer underneath the image
  local w, h = vim.api.nvim_win_get_width(win), vim.api.nvim_win_get_height(win)
  local pos = vim.fn.win_screenpos(win) -- the corner of the border, not of the text area
  local border = vim.api.nvim_win_get_config(win).border
  local function has(i)
    local c = type(border) == "table" and border[i]
    if type(c) == "table" then c = c[1] end
    return type(c) == "string" and c ~= ""
  end
  pos = { pos[1] + (has(2) and 1 or 0), pos[2] + (has(8) and 1 or 0) }
  local box = table.concat({ pos[1], pos[2], w, h }, ":")
  local bg = window_bg(win)
  local key = table.concat({ tpl.name, tpl.pages, w, h, bg, vim.fn.getftime(pdf) }, ":")
  local function draw_now(b64)
    if not (vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf) then return end
    if iterm.shown and iterm.shown ~= box then vim.cmd("redraw!") end -- moved or resized
    vim.cmd("redraw") -- let Neovim finish drawing the empty window first
    iterm.shown = box
    vim.api.nvim_ui_send(("\0277\27[%d;%dH\27]1337;File=inline=1;width=%d;height=%d;preserveAspectRatio=%d;doNotMoveCursor=1:%s\a\0278")
      :format(pos[1], pos[2], w, h, static and 1 or 0, b64))
  end
  -- Draw only after snacks has finished updating the window (title etc.): any repaint of the
  -- window after the image is drawn would paint over it.
  local function draw(b64)
    vim.defer_fn(function() draw_now(b64) end, 40)
  end
  if iterm.cache[key] then return draw(iterm.cache[key]) end
  if static then
    local f = io.open(static, "rb")
    if not f then return end
    iterm.cache[key] = vim.base64.encode(f:read("*a"))
    f:close()
    return draw(iterm.cache[key])
  end
  local png = vim.fn.tempname() .. ".png"
  local pw = 20 -- pixels per cell column (Retina-sharp); rows follow the cell shape
  vim.system({ viewer.exe, "--preview-png", pdf, png, tpl.pages, tostring(w * pw),
    tostring(math.floor(h * pw * cell_aspect())), bg }, {}, vim.schedule_wrap(function(res)
    if res.code ~= 0 then return end
    local f = io.open(png, "rb")
    if not f then return end
    local data = f:read("*a")
    f:close()
    os.remove(png)
    iterm.cache[key] = vim.base64.encode(data)
    draw(iterm.cache[key])
  end))
end

local function image_supported()
  local ok, yes = pcall(function() return Snacks.image.supports_terminal() end)
  return ok and yes
end

--- Without the native macOS TexView (Windows, Linux): show the template's ready-made preview.png
--- with the terminal's image support (kitty, Ghostty, WezTerm, iTerm2), or as text art with
--- chafa if it is installed. Otherwise the picker shows the source.
local function show_static(ctx, tpl)
  local png = M.dir .. "/" .. tpl.name .. "/preview.png"
  if vim.fn.filereadable(png) == 0 then return false end
  -- Windows: image escape codes may not survive the console layer (ConPTY); text art always does
  local win32 = vim.fn.has("win32") == 1
  if not win32 and is_iterm() then
    iterm_page(ctx, tpl, png, nil, png)
    return true
  end
  local buf = ctx.preview:scratch()
  if not win32 and image_supported() then
    Snacks.image.buf.attach(buf, { src = png })
    return true
  end
  if vim.fn.executable("chafa") == 0 then return false end
  local win = ctx.win
  local w, h = vim.api.nvim_win_get_width(win) - 1, vim.api.nvim_win_get_height(win)
  local key = table.concat({ "chafa", tpl.name, w, h }, ":")
  local function paint(text)
    if not (vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf) then
      return
    end
    local chan = vim.api.nvim_open_term(buf, {})
    vim.api.nvim_chan_send(chan, "\27[?25l" .. text:gsub("\r?\n", "\r\n"))
  end
  if art[key] then
    paint(art[key])
  else
    vim.system({ "chafa", "--size", w .. "x" .. h, "--format", "symbols", "--animate", "off", "--polite", "on", png },
      { text = true }, vim.schedule_wrap(function(res)
        if res.code ~= 0 or (res.stdout or "") == "" then return end
        art[key] = res.stdout
        paint(res.stdout)
      end))
  end
  return true
end

---@return boolean shown
local function show_page(ctx, tpl)
  local pdf = sample_pdf(tpl)
  local viewer = require("texvim.viewer")
  if viewer.backend() ~= "texview" then return show_static(ctx, tpl) end
  if vim.fn.filereadable(pdf) == 0 or not viewer.up_to_date() then return false end
  local win = ctx.win
  local page = tpl.pages:match("^%d+")
  if is_iterm() then
    iterm_page(ctx, tpl, pdf, viewer)
    return true
  end
  if image_supported() then
    local png = vim.fn.stdpath("cache") .. "/template-previews/" .. tpl.name .. "-" .. page .. ".png"
    local buf = ctx.preview:scratch()
    local function attach()
      if vim.api.nvim_buf_is_valid(buf) then Snacks.image.buf.attach(buf, { src = png }) end
    end
    if vim.uv.fs_stat(png) and vim.uv.fs_stat(png).mtime.sec >= vim.uv.fs_stat(pdf).mtime.sec then
      attach()
    else
      vim.fn.mkdir(vim.fn.fnamemodify(png, ":h"), "p")
      vim.system({ viewer.exe, "--render-test", pdf, png, page }, {}, vim.schedule_wrap(function(res)
        if res.code == 0 then attach() end
      end))
    end
    return true
  end
  local w, h = vim.api.nvim_win_get_width(win) - 1, vim.api.nvim_win_get_height(win)
  local key = table.concat({ tpl.name, w, h, vim.fn.getftime(pdf) }, ":")
  local buf = ctx.preview:scratch()
  local function paint(text)
    if not vim.api.nvim_buf_is_valid(buf) or not vim.api.nvim_win_is_valid(win)
        or vim.api.nvim_win_get_buf(win) ~= buf then
      return -- the user has moved on to another template
    end
    local chan = vim.api.nvim_open_term(buf, {})
    vim.api.nvim_chan_send(chan, "\27[?25l" .. text) -- hide the terminal cursor, then draw
  end
  if art[key] then
    paint(art[key])
  else
    vim.system(
      { viewer.exe, "--ansi", pdf, tostring(w), tostring(h), tpl.pages, ("%.3f"):format(cell_aspect()) },
      {},
      vim.schedule_wrap(function(res)
        if res.code ~= 0 or res.stdout == "" then return end
        art[key] = res.stdout
        paint(res.stdout)
      end)
    )
  end
  return true
end

local function preview(ctx)
  local tpl = ctx.item.tpl
  if not show_source and show_page(ctx, tpl) then
    local n = select(2, tpl.pages:gsub(",", "")) + 1
    ctx.preview:set_title(("%s · sample page%s %s   (Ctrl-S: source)"):format(
      tpl.name, n > 1 and "s" or "", tpl.pages:gsub(",", ", ")))
    return
  end
  iterm_clear()
  Snacks.picker.preview.file(ctx)
  ctx.preview:set_title(tpl.name .. "/main.tex   (Ctrl-S: sample page)")
end

local function item_title(name, count)
  return ("%s · %d template%s"):format(name, count, count == 1 and "" or "s")
end

local ALL = "All templates"

--- First page of the picker: the categories, with the templates in each on the right.
--- Typing a template's name (e.g. "cornell") finds its category too.
function M.pick()
  local items = {}
  local function add(cat, templates)
    local names = vim.tbl_map(function(t) return t.name end, templates)
    local lines = { cat.desc, "" }
    for _, t in ipairs(templates) do
      lines[#lines + 1] = ("- **%s**: %s"):format(t.name, t.desc)
    end
    items[#items + 1] = {
      text = cat.name .. " " .. (cat.name == ALL and "" or table.concat(names, " ")),
      cat = cat, count = #templates,
      preview = { text = table.concat(lines, "\n"), ft = "markdown" },
    }
  end
  for _, cat in ipairs(M.categories) do
    add(cat, vim.tbl_filter(function(t) return t.cat == cat.name end, M.list))
  end
  add({ name = ALL, icon = "󰉋 ", desc = "Every template in one list" }, M.list)
  return Snacks.picker({
    title = "New LaTeX project: choose a category",
    items = items,
    format = function(item)
      return {
        { item.cat.icon, "SnacksPickerIcon" },
        { ("%-19s"):format(item.cat.name), "SnacksPickerLabel" },
        { ("%2d  "):format(item.count), "SnacksPickerDimmed" },
        { item.cat.desc, "SnacksPickerComment" },
      }
    end,
    preview = function(ctx)
      Snacks.picker.preview.preview(ctx)
      ctx.preview:set_title(item_title(ctx.item.cat.name, ctx.item.count))
    end,
    sort = { fields = { "score:desc", "idx" } },
    layout = { preset = "default", layout = { width = 0.9, height = 0.9 } },
    confirm = function(picker, item)
      picker:close()
      if item then vim.schedule(function() M.pick_template(item.cat.name) end) end
    end,
  })
end

--- Second page: the templates of one category (sample page on the right).
--- <CR> create, <BS> back to the categories, <C-s> page/source, <C-o> open the sample PDF
---@param category string
function M.pick_template(category)
  local items = {}
  for _, t in ipairs(vim.tbl_filter(function(t) return category == ALL or t.cat == category end, M.list)) do
    table.insert(items, {
      text = t.name .. " " .. t.desc,
      file = M.dir .. "/" .. t.name .. "/main.tex",
      tpl = t,
    })
  end
  show_source = false
  local viewer = require("texvim.viewer")
  if not viewer.up_to_date() then viewer.build() end -- page previews need a current TexView
  return Snacks.picker({
    title = category .. "  (Enter: create · Backspace: categories · Ctrl-S: page / source · Ctrl-O: PDF)",
    items = items,
    format = function(item)
      return {
        { item.tpl.icon, "SnacksPickerIcon" },
        { ("%-16s"):format(item.tpl.name), "SnacksPickerLabel" },
        { item.tpl.desc, "SnacksPickerComment" },
      }
    end,
    preview = preview,
    on_close = iterm_clear,
    layout = { preset = "default", layout = { width = 0.9, height = 0.9 } },
    confirm = function(picker, item)
      picker:close()
      if item then vim.schedule(function() ask_folder(item.tpl) end) end
    end,
    actions = {
      categories = function(picker)
        if picker.input:get() ~= "" then -- still deleting what you typed
          return vim.api.nvim_feedkeys(vim.keycode("<BS>"), "n", false)
        end
        picker:close()
        vim.schedule(M.pick)
      end,
      sample_pdf = function(_, item) if item then open_preview(item.tpl) end end,
      toggle_source = function(picker)
        show_source = not show_source
        picker.preview.item = nil -- otherwise snacks keeps the old buffer for the same file
        picker.preview:show(picker, { force = true })
        picker:update_titles()
      end,
    },
    win = {
      input = { keys = {
        ["<BS>"] = { "categories", mode = { "n", "i" } },
        ["<C-o>"] = { "sample_pdf", mode = { "n", "i" } },
        ["<C-s>"] = { "toggle_source", mode = { "n", "i" } },
      } },
      list = { keys = { ["<BS>"] = "categories", ["<C-o>"] = "sample_pdf", ["<C-s>"] = "toggle_source" } },
    },
  })
end

--- :TexNew                    -> picker
--- :TexNew <template> [folder] -> create directly
vim.api.nvim_create_user_command("TexNew", function(cmd)
  local template, folder = cmd.fargs[1], cmd.fargs[2]
  if not template then return M.pick() end
  if not get(template) then
    return vim.notify("Unknown template: " .. template .. " (try: " .. table.concat(M.names(), ", ") .. ")",
      vim.log.levels.ERROR)
  end
  if folder then with_author(function() M.create(template, folder) end) else ask_folder(get(template)) end
end, {
  nargs = "*",
  desc = "New LaTeX project from a template",
  complete = function(arglead, line)
    if #vim.split(line, "%s+") <= 2 then
      return vim.tbl_filter(function(n) return n:find(arglead, 1, true) == 1 end, M.names())
    end
    return vim.fn.getcompletion(arglead, "dir")
  end,
})

--- :TexAuthor [name]        your name for new documents
vim.api.nvim_create_user_command("TexAuthor", function(cmd)
  local function save(name)
    if not name or vim.trim(name) == "" then return end
    settings.set("author", vim.trim(name))
    vim.notify("New documents will use: " .. vim.trim(name), vim.log.levels.INFO, { title = "texvim" })
  end
  if cmd.args ~= "" then return save(cmd.args) end
  vim.ui.input({ prompt = "Your name (for new documents): ", default = settings.get("author") or git_name() }, save)
end, { nargs = "?", desc = "Set your name for new documents" })

--- :TexProjectsFolder [path]   where new projects go
vim.api.nvim_create_user_command("TexProjectsFolder", function(cmd)
  local function save(dir)
    if not dir or vim.trim(dir) == "" then return end
    dir = vim.fs.normalize(vim.fn.fnamemodify(vim.fn.expand(vim.trim(dir)), ":p")):gsub("/$", "")
    vim.fn.mkdir(dir, "p")
    settings.set("projects_dir", dir)
    vim.notify("New projects go in " .. vim.fn.fnamemodify(dir, ":~"), vim.log.levels.INFO, { title = "texvim" })
  end
  if cmd.args ~= "" then return save(cmd.args) end
  vim.ui.input({ prompt = "Folder for new projects: ", default = settings.projects_dir(), completion = "dir" }, save)
end, { nargs = "?", complete = "dir", desc = "Set the folder new projects go in" })

return M
