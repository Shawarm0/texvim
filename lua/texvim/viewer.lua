-- TexView: the built-in PDF viewer.
--   * reloads after every compile with no flash, keeping your scroll position and zoom
--   * follows the cursor: if the line you are editing is off-screen, the PDF scrolls to it
--   * double-click in the PDF jumps to that line in Neovim (SyncTeX)
-- Two implementations with the same features and keys:
--   * macOS: a native app (Swift source in viewer/, built automatically with swiftc)
--   * Windows, Linux (and macOS without Xcode tools): TexView Web, served by Neovim itself
--     to a browser window (lua/texvim/web.lua, viewer/web/). Nothing to install.
-- Force one with  vim.g.texvim_viewer = "web"  or  "texview"  (before plugins load).
local M = {}

M.src = vim.fn.stdpath("config") .. "/viewer"
M.app = vim.fn.stdpath("data") .. "/texview/TexView.app"
M.exe = M.app .. "/Contents/MacOS/texview"

local building = false
local queued ---@type table?
local opened = {} ---@type table<string, boolean> PDFs whose window was opened during this compile session

--- "texview" (native macOS app) or "web".
function M.backend()
  local forced = vim.g.texvim_viewer
  if forced == "web" then return "web" end
  if vim.fn.has("mac") == 1
      and (forced == "texview" or vim.fn.executable("swiftc") == 1 or vim.fn.executable(M.exe) == 1) then
    return "texview"
  end
  return "web"
end

local function web() return require("texvim.web") end

local function mtime(path)
  local st = vim.uv.fs_stat(path)
  return st and st.mtime.sec or 0
end

local function up_to_date()
  if M.backend() ~= "texview" then return true end
  if vim.fn.executable(M.exe) == 0 then return false end
  local bin = mtime(M.exe)
  if mtime(M.src .. "/Info.plist") > bin then return false end
  for _, f in ipairs(vim.fn.glob(M.src .. "/*.swift", false, true)) do
    if mtime(f) > bin then return false end
  end
  return true
end
M.up_to_date = up_to_date

local function send_now(args)
  local cmd = { M.exe, "--cli" }
  for k, v in pairs(args) do
    cmd[#cmd + 1] = k .. "=" .. tostring(v)
  end
  vim.system(cmd, { text = true })
end

--- Build TexView if it is missing or older than its source. Calls `done(ok)` when ready.
function M.build(done)
  if building or M.backend() ~= "texview" then return end
  if vim.fn.executable("swiftc") == 0 then
    vim.notify("TexView needs the Xcode command line tools: run  xcode-select --install", vim.log.levels.ERROR)
    return
  end
  building = true
  vim.system({ M.src .. "/build.sh" }, { text = true }, vim.schedule_wrap(function(res)
    building = false
    local ok = res.code == 0 and vim.fn.executable(M.exe) == 1
    if not ok then
      vim.notify("TexView build failed:\n" .. (res.stderr or "") .. (res.stdout or ""), vim.log.levels.ERROR)
    end
    if done then done(ok) end
    if ok and queued then
      send_now(queued)
      queued = nil
    end
  end))
end

local function send(args)
  if up_to_date() then return send_now(args) end
  queued = args -- latest request wins; sent once the build finishes
  M.build()
end

-- Stable path (e.g. /opt/homebrew/bin/nvim), not the versioned Cellar path that `brew upgrade` removes
local function nvim_path()
  local p = vim.fn.exepath("nvim")
  return p ~= "" and p or vim.v.progpath
end

local function common_args(pdf)
  return {
    pdf = vim.fn.fnamemodify(pdf, ":p"),
    nvim = nvim_path(),
    appname = vim.env.NVIM_APPNAME or "nvim",
  }
end

local function cursor_args(args)
  local name = vim.api.nvim_buf_get_name(0)
  if vim.bo.filetype == "tex" and name ~= "" then
    args.line = vim.fn.line(".")
    args.tex = vim.fn.fnamemodify(name, ":p")
  end
  return args
end

--- Called after every compile (success or failure): open the viewer the first time, then reload.
function M.on_compile()
  local ok, pdf = pcall(vim.fn.eval, "b:vimtex.compiler.get_file('pdf')")
  if not ok or type(pdf) ~= "string" or vim.fn.filereadable(pdf) == 0 then return end
  local args = cursor_args(common_args(pdf))
  if M.backend() == "web" then
    local first = not opened[args.pdf]
    opened[args.pdf] = true
    return web().show(args.pdf, { open = first, reload = not first, line = args.line, tex = args.tex, flash = first })
  end
  if opened[args.pdf] then
    args.action = "reload" -- no-op if you closed the window; <leader>lv brings it back
  else
    opened[args.pdf] = true
    args.action = "open"
  end
  send(args)
end

--- Compiler stopped: the next compile opens the viewer again (like VimTeX's own viewers).
function M.on_stop()
  local ok, pdf = pcall(vim.fn.eval, "b:vimtex.compiler.get_file('pdf')")
  if ok and type(pdf) == "string" then opened[vim.fn.fnamemodify(pdf, ":p")] = nil end
end

--- Open any PDF (e.g. template previews), no SyncTeX.
function M.open(pdf)
  if M.backend() == "web" then return web().show(pdf, { open = true }) end
  local args = common_args(pdf)
  args.action = "open"
  send(args)
end

--- Forward search: show the cursor's line in the PDF (<leader>lv).
function M.view()
  if M.backend() == "texview" then return vim.cmd("VimtexView") end
  local ok, pdf = pcall(vim.fn.eval, "b:vimtex.compiler.get_file('pdf')")
  if not ok or type(pdf) ~= "string" or vim.fn.filereadable(pdf) == 0 then
    return vim.notify("No PDF yet: compile first (Space l l)", vim.log.levels.WARN)
  end
  local args = cursor_args(common_args(pdf))
  opened[args.pdf] = true
  web().show(args.pdf, { open = true, line = args.line, tex = args.tex, force = true, flash = true })
end

--- Settings for VimTeX's "general" viewer, so :VimtexView / <leader>lv do a forward search in TexView.
function M.setup_vimtex()
  if M.backend() == "web" then
    vim.g.vimtex_view_enabled = 0 -- texvim.web does viewing and SyncTeX itself
    -- the window title lets a double-click in the browser bring this terminal back to the front
    vim.o.title = true
    vim.o.titlestring = "texvim - %t"
    vim.api.nvim_create_user_command("TexViewOpen", function() M.view() end, { desc = "Open the PDF viewer" })
    return
  end
  vim.g.vimtex_view_method = "general"
  vim.g.vimtex_view_general_viewer = M.exe
  vim.g.vimtex_view_general_options = table.concat({
    "--cli action=sync force=1 pdf=@pdf line=@line tex=@tex",
    "nvim=" .. vim.fn.shellescape(nvim_path()),
    "appname=" .. vim.fn.shellescape(vim.env.NVIM_APPNAME or "nvim"),
  }, " ")
  vim.g.vimtex_view_automatic = 0 -- texvim.live opens/reloads the viewer itself (also after failed compiles)
  vim.api.nvim_create_user_command("TexViewBuild", function()
    M.build(function(ok) if ok then vim.notify("TexView rebuilt (reopens on the next compile or <leader>lv)") end end)
  end, { desc = "Rebuild the TexView PDF viewer from viewer/*.swift" })
  if not up_to_date() then
    vim.schedule(function() M.build() end)
  end
end

return M
