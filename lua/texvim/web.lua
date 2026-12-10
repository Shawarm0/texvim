-- TexView Web: the PDF viewer on Windows and Linux (and on macOS without Xcode tools).
--
-- Neovim itself serves the viewer: a tiny HTTP server on 127.0.0.1 (vim.uv, no dependencies)
-- hands a browser window the viewer page (viewer/web/, built on Mozilla's PDF.js, which is
-- bundled) and the PDF, and pushes "reload" and "show this line" events to it. Double-click in
-- the page posts the click back here; SyncTeX turns it into file + line and Neovim jumps there.
-- Nothing else to install: any modern browser works; Chrome/Edge/Chromium open it as an app
-- window without tabs or address bar.
local M = {}

local uv = vim.uv
local is_win = vim.fn.has("win32") == 1

M.root = vim.fn.stdpath("config") .. "/viewer/web"
local data_dir = vim.fn.stdpath("data") .. "/texview"

local server ---@type uv.uv_tcp_t?
M.port = nil ---@type integer?
local docs = {} ---@type table<string, {pdf: string, version: integer}>
local clients = {} ---@type table<string, uv.uv_tcp_t[]> SSE connections per document id
local heartbeat ---@type uv.uv_timer_t?

-- MARK: small helpers

local function read_file(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

local function write_file(path, s)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
  local tmp = path .. ".tmp"
  local f = io.open(tmp, "wb")
  if not f then return false end
  f:write(s)
  f:close()
  os.remove(path) -- Windows: rename does not replace
  return os.rename(tmp, path)
end

--- Absolute, symlinks resolved, forward slashes: one spelling per file.
local function norm(path)
  path = vim.fn.fnamemodify(path, ":p")
  path = uv.fs_realpath(path) or path
  return vim.fs.normalize(path)
end

--- Stable id for a PDF (same across Neovim sessions, so an open viewer reconnects by itself).
local function doc_id(pdf)
  local key = norm(pdf)
  if is_win then key = key:lower() end
  return vim.fn.sha256(key):sub(1, 16)
end

--- Random secret required by every request that reads or changes something, so other web pages
--- open in the browser cannot talk to Neovim. Kept on disk: a viewer left open keeps working
--- when Neovim restarts.
local token = (function()
  local file = data_dir .. "/token"
  local t = read_file(file)
  if t and #vim.trim(t) >= 32 then return vim.trim(t) end
  local bytes = {}
  local rnd = uv.random(24)
  for i = 1, #rnd do bytes[i] = ("%02x"):format(rnd:byte(i)) end
  t = table.concat(bytes)
  write_file(file, t)
  return t
end)()

--- Remember which PDFs have ids (so a viewer reopened before the first compile can load).
local registry_file = data_dir .. "/documents.json"
local function load_registry()
  local ok, t = pcall(vim.json.decode, read_file(registry_file) or "{}")
  if ok and type(t) == "table" then
    for id, pdf in pairs(t) do
      if type(pdf) == "string" and not docs[id] then docs[id] = { pdf = pdf, version = 0 } end
    end
  end
end
local function save_registry()
  local t = {}
  for id, d in pairs(docs) do t[id] = d.pdf end
  write_file(registry_file, vim.json.encode(t))
end

local mime = {
  html = "text/html; charset=utf-8", js = "text/javascript; charset=utf-8", mjs = "text/javascript; charset=utf-8",
  css = "text/css; charset=utf-8", json = "application/json", svg = "image/svg+xml", png = "image/png",
  gif = "image/gif", wasm = "application/wasm", pdf = "application/pdf", ico = "image/x-icon",
}

-- MARK: HTTP

local function respond(sock, status, headers, body)
  body = body or ""
  local lines = { "HTTP/1.1 " .. status }
  headers = headers or {}
  headers["Content-Length"] = tostring(#body)
  headers["Connection"] = "close"
  headers["Cache-Control"] = headers["Cache-Control"] or "no-store"
  headers["X-Content-Type-Options"] = "nosniff"
  for k, v in pairs(headers) do lines[#lines + 1] = k .. ": " .. v end
  sock:write(table.concat(lines, "\r\n") .. "\r\n\r\n" .. body, function()
    if not sock:is_closing() then sock:close() end
  end)
end

local function json(sock, value, status)
  respond(sock, status or "200 OK", { ["Content-Type"] = "application/json" }, vim.json.encode(value))
end

local function send_event(id, name, payload)
  local list = clients[id]
  if not list then return 0 end
  local msg = ("event: %s\ndata: %s\n\n"):format(name, vim.json.encode(payload or {}))
  local alive = {}
  for _, c in ipairs(list) do
    if not c:is_closing() then
      c:write(msg)
      alive[#alive + 1] = c
    end
  end
  clients[id] = alive
  return #alive
end

local function connected(id)
  local n = 0
  for _, c in ipairs(clients[id] or {}) do
    if not c:is_closing() then n = n + 1 end
  end
  return n
end

-- MARK: SyncTeX

local function synctex() return vim.fn.exepath("synctex") ~= "" and vim.fn.exepath("synctex") or "synctex" end

--- Source line -> boxes in the PDF (page, h, v, W, H in PDF points from the page's top-left).
local function synctex_view(pdf, line, tex, cb)
  vim.system({ synctex(), "view", "-i", ("%d:0:%s"):format(line, tex), "-o", pdf }, { text = true },
    function(res)
      local boxes, cur = {}, {}
      local function flush()
        if cur.Page and cur.h and cur.v then
          boxes[#boxes + 1] = { page = tonumber(cur.Page), h = tonumber(cur.h), v = tonumber(cur.v),
            w = tonumber(cur.W) or 0, ht = tonumber(cur.H) or 0 }
        end
        cur = {}
      end
      for l in (res.stdout or ""):gmatch("[^\r\n]+") do
        local k, v = l:match("^(%w+):(.*)$")
        if k == "Output" then flush() end
        if k then cur[k] = v end
      end
      flush()
      vim.schedule(function() cb(boxes) end)
    end)
end

--- PDF click -> source file and line.
local function synctex_edit(pdf, page, x, y, cb)
  vim.system({ synctex(), "edit", "-o", ("%d:%d:%d:%s"):format(page, x, y, pdf) }, { text = true }, function(res)
    local file, line
    for l in (res.stdout or ""):gmatch("[^\r\n]+") do
      if l:match("^Input:") then file = l:sub(7) end
      if l:match("^Line:") and not line then line = tonumber(l:sub(6)) end
    end
    vim.schedule(function()
      if file and line and line > 0 then cb(norm(file), line) else cb(nil) end
    end)
  end)
end

--- Bring the terminal running Neovim to the front after a jump from the PDF (best effort: the
--- window title is set to "texvim - <file>" for this).
local function focus_editor()
  if vim.g.texview_focus_editor == false then return end
  local title = vim.o.title and ("texvim - " .. vim.fn.expand("%:t")) or nil -- see config/options.lua
  if is_win then
    if title then
      vim.system({ "powershell", "-NoProfile", "-NonInteractive", "-Command",
        ("(New-Object -ComObject WScript.Shell).AppActivate('%s') | Out-Null"):format(title:gsub("'", "''")) },
        { detach = true })
    end
  elseif vim.fn.has("mac") == 1 then
    local app = ({ ["iTerm.app"] = "iTerm", Apple_Terminal = "Terminal", WezTerm = "WezTerm", ghostty = "Ghostty",
      vscode = "Visual Studio Code" })[vim.env.TERM_PROGRAM or ""]
    if app then vim.system({ "open", "-a", app }, { detach = true }) end
  elseif vim.env.WINDOWID and vim.fn.executable("xdotool") == 1 then
    vim.system({ "xdotool", "windowactivate", vim.env.WINDOWID }, { detach = true })
  elseif title and vim.fn.executable("wmctrl") == 1 then
    vim.system({ "wmctrl", "-a", title }, { detach = true })
  end
end

--- Jump to file:line in this Neovim (like VimTeX's inverse search, without a second process).
local function jump_to(file, line)
  local target
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local name = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win))
    if name ~= "" and norm(name) == file then target = win break end
  end
  if target then
    vim.api.nvim_set_current_win(target)
  else
    vim.cmd.edit(vim.fn.fnameescape(file))
  end
  local last = vim.api.nvim_buf_line_count(0)
  vim.api.nvim_win_set_cursor(0, { math.min(line, last), 0 })
  vim.cmd("normal! zvzz")
  focus_editor()
end

-- MARK: routes

local function highlights_file(id) return data_dir .. "/highlights/" .. id .. ".json" end

local function handle(sock, req)
  -- Only this machine, by name: refuses DNS-rebinding tricks from web pages.
  local host = (req.headers["host"] or ""):lower()
  if host ~= ("127.0.0.1:%d"):format(M.port) and host ~= ("localhost:%d"):format(M.port) then
    return respond(sock, "403 Forbidden")
  end
  local path, query = req.target:match("^([^?]*)%??(.*)$")
  local params = {}
  for k, v in query:gmatch("([^&=]+)=([^&]*)") do params[k] = v end
  local authed = params.t == token

  -- the viewer page and its files (no secrets in them)
  if req.method == "GET" and path:match("^/view/%x+$") then
    local html = read_file(M.root .. "/index.html")
    return respond(sock, html and "200 OK" or "404 Not Found", { ["Content-Type"] = mime.html }, html or "")
  end
  if req.method == "GET" and path:match("^/app/") then
    local rel = path:sub(6)
    if rel:find("%.%.") or rel:find("\\", 1, true) then return respond(sock, "403 Forbidden") end
    local body = read_file(M.root .. "/" .. rel)
    if not body then return respond(sock, "404 Not Found") end
    local ext = rel:match("%.(%w+)$") or ""
    return respond(sock, "200 OK", {
      ["Content-Type"] = mime[ext] or "application/octet-stream",
      ["Cache-Control"] = rel:match("^pdfjs/") and "max-age=86400" or "no-store",
    }, body)
  end

  if not authed then return respond(sock, "403 Forbidden") end
  local id = path:match("^/%a+/(%x+)")
  local doc = id and docs[id]

  if req.method == "GET" and path:match("^/pdf/") then
    local body = doc and read_file(doc.pdf)
    if not body then return respond(sock, "404 Not Found") end
    return respond(sock, "200 OK", { ["Content-Type"] = mime.pdf }, body)
  end

  if req.method == "GET" and path:match("^/events/") then
    if not doc then return respond(sock, "404 Not Found") end
    sock:write(table.concat({
      "HTTP/1.1 200 OK", "Content-Type: text/event-stream", "Cache-Control: no-store", "Connection: keep-alive",
      "X-Content-Type-Options: nosniff", "", "retry: 1000", "", "",
    }, "\r\n"))
    clients[id] = clients[id] or {}
    table.insert(clients[id], sock)
    sock:write(("event: hello\ndata: %s\n\n"):format(vim.json.encode({
      name = vim.fn.fnamemodify(doc.pdf, ":t"), path = doc.pdf, version = doc.version,
    })))
    return
  end

  if path:match("^/api/%x+/highlights$") then
    if not doc then return respond(sock, "404 Not Found") end
    if req.method == "GET" then
      return respond(sock, "200 OK", { ["Content-Type"] = "application/json" },
        read_file(highlights_file(id)) or '{"highlights":[]}')
    elseif req.method == "PUT" then
      local ok = pcall(vim.json.decode, req.body)
      if not ok then return respond(sock, "400 Bad Request") end
      write_file(highlights_file(id), req.body)
      return json(sock, { ok = true })
    end
  end

  if req.method == "POST" and path:match("^/api/%x+/inverse$") then
    local ok, p = pcall(vim.json.decode, req.body)
    if not doc or not ok or type(p) ~= "table" then return respond(sock, "400 Bad Request") end
    synctex_edit(doc.pdf, p.page, p.x, p.y, function(file, line)
      if not file then return json(sock, { ok = false }) end
      json(sock, { ok = true, file = file, line = line })
      jump_to(file, line)
    end)
    return
  end

  respond(sock, "404 Not Found")
end

local function on_connection(err)
  if err then return end
  local sock = uv.new_tcp()
  server:accept(sock)
  local buf = ""
  local req ---@type table?
  sock:read_start(function(rerr, chunk)
    if rerr or not chunk then
      sock:read_stop()
      if not sock:is_closing() then sock:close() end
      return
    end
    if req and req.done then return end -- SSE clients send nothing more
    buf = buf .. chunk
    if not req then
      local head_end = buf:find("\r\n\r\n", 1, true)
      if not head_end then
        if #buf > 65536 then sock:close() end
        return
      end
      local head = buf:sub(1, head_end - 1)
      buf = buf:sub(head_end + 4)
      local method, target = head:match("^(%u+) (%S+) HTTP/1%.%d")
      if not method then return sock:close() end
      req = { method = method, target = target, headers = {} }
      for k, v in head:gmatch("\r\n([^:\r\n]+):%s*([^\r\n]*)") do req.headers[k:lower()] = v end
      req.length = tonumber(req.headers["content-length"] or "0") or 0
      if req.length > 32 * 1024 * 1024 then return sock:close() end
    end
    if #buf >= req.length then
      req.body = buf:sub(1, req.length)
      req.done = true
      vim.schedule(function()
        local ok, e = pcall(handle, sock, req)
        if not ok and not sock:is_closing() then
          respond(sock, "500 Internal Server Error", { ["Content-Type"] = "text/plain" }, tostring(e))
        end
      end)
    end
  end)
end

--- Start the server (once per Neovim). Prefers a fixed port, so a viewer left open from an
--- earlier session reconnects; falls back to any free port (e.g. a second Neovim).
function M.start()
  if server then return true end
  load_registry()
  for _, port in ipairs({ tonumber(vim.g.texview_port) or 47317, 0 }) do
    local s = uv.new_tcp()
    local ok = s:bind("127.0.0.1", port) and s:listen(64, on_connection)
    if ok then
      server = s
      M.port = s:getsockname().port
      break
    end
    s:close()
  end
  if not server then
    vim.notify("TexView: could not start the viewer server", vim.log.levels.ERROR)
    return false
  end
  heartbeat = uv.new_timer()
  heartbeat:start(15000, 15000, vim.schedule_wrap(function()
    for id in pairs(clients) do
      for _, c in ipairs(clients[id]) do
        if not c:is_closing() then c:write(":\n\n") end -- keeps the connection open, finds dead ones
      end
      send_event(id, "ping", {})
    end
  end))
  vim.api.nvim_create_autocmd("VimLeavePre", {
    callback = function()
      for id in pairs(clients) do send_event(id, "bye", {}) end
      if heartbeat then heartbeat:close() end
      if server then server:close() end
    end,
  })
  return true
end

function M.url(pdf)
  local id = doc_id(pdf)
  return ("http://127.0.0.1:%d/view/%s?t=%s"):format(M.port, id, token)
end

local function register(pdf)
  pdf = norm(pdf)
  local id = doc_id(pdf)
  if not docs[id] or docs[id].pdf ~= pdf then
    docs[id] = { pdf = pdf, version = 0 }
    save_registry()
  end
  return id, docs[id]
end

-- MARK: opening a browser window

local function browser_app()
  if vim.g.texview_browser then return vim.g.texview_browser end
  local candidates
  if is_win then
    local pf, pf86, local_ = vim.env.ProgramFiles or "C:/Program Files", vim.env["ProgramFiles(x86)"]
      or "C:/Program Files (x86)", vim.env.LOCALAPPDATA or ""
    candidates = {
      pf86 .. "/Microsoft/Edge/Application/msedge.exe", pf .. "/Microsoft/Edge/Application/msedge.exe",
      pf .. "/Google/Chrome/Application/chrome.exe", local_ .. "/Google/Chrome/Application/chrome.exe",
      pf .. "/BraveSoftware/Brave-Browser/Application/brave.exe", "msedge", "chrome",
    }
  elseif vim.fn.has("mac") == 1 then
    candidates = {
      "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
      "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
      "/Applications/Chromium.app/Contents/MacOS/Chromium",
      "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
    }
  else
    candidates = { "chromium", "chromium-browser", "google-chrome", "google-chrome-stable", "microsoft-edge",
      "microsoft-edge-stable", "brave-browser", "vivaldi" }
  end
  for _, c in ipairs(candidates) do
    if vim.fn.executable(c) == 1 then return vim.fn.exepath(c) ~= "" and vim.fn.exepath(c) or c end
  end
end

local function open_browser(url)
  local app = browser_app()
  if app == "default" then app = nil end
  if app then
    -- a window of its own, without tabs or address bar
    local ok = pcall(vim.system, { app, "--app=" .. url, "--new-window" }, { detach = true })
    if ok then return end
  end
  vim.ui.open(url)
end

-- MARK: public API (used by texvim.viewer)

---@param pdf string
---@param opts? {line?: integer, tex?: string, force?: boolean, flash?: boolean, open?: boolean, reload?: boolean}
function M.show(pdf, opts)
  opts = opts or {}
  if not M.start() then return end
  local id, doc = register(pdf)
  if opts.reload then
    doc.version = doc.version + 1
    send_event(id, "reload", { version = doc.version })
  end
  if opts.line and opts.tex then
    synctex_view(doc.pdf, opts.line, opts.tex, function(boxes)
      if #boxes > 0 then
        send_event(id, "sync", { boxes = boxes, force = opts.force or false, flash = opts.flash ~= false })
      end
    end)
  end
  if opts.open and connected(id) == 0 then
    -- a viewer left open earlier reconnects within a second: give it the chance first
    vim.defer_fn(function()
      if connected(id) == 0 then open_browser(M.url(pdf)) end
    end, 1200)
  end
end

function M.status()
  return { port = M.port, documents = vim.tbl_count(docs), clients = vim.tbl_map(function(l) return #l end, clients) }
end

return M
