-- Open an existing project, from the start screen (p) or anywhere (Space f p, :TexOpen).
--   pick()    search your projects: folders with .tex files in the projects folder, in your
--             home folder, and wherever you recently edited one
--   browse()  walk through any folder on the computer and open it
--   open(dir) work in that folder: make it the working folder and open its main file
local M = {}
local settings = require("texvim.settings")
local is_win = vim.fn.has("win32") == 1

local skip = { node_modules = true, __pycache__ = true, AppData = true, Library = true }
-- macOS asks for permission when a program looks into these, so the home scan leaves them out
local private = vim.fn.has("mac") == 1
  and { Desktop = true, Documents = true, Downloads = true, Movies = true, Music = true, Pictures = true } or {}

local function norm(p)
  p = vim.fs.normalize(p)
  return p:match("^%a:$") and p .. "/" or p -- "C:" alone means "current folder on C:"
end
local function join(dir, name) return (dir:gsub("/$", "")) .. "/" .. name end
local function key(p) return is_win and norm(p):lower() or norm(p) end
local function home() return norm(vim.uv.os_homedir() or "~") end
local function short(p) return vim.fn.fnamemodify(p, ":~"):gsub("\\", "/") end

--- The folders and .tex files directly inside `dir` (nil when it can't be read).
local function scan(dir)
  local handle = vim.uv.fs_scandir(dir)
  if not handle then return nil end
  local dirs, tex = {}, {}
  while true do
    local name, kind = vim.uv.fs_scandir_next(handle)
    if not name then break end
    if kind == "link" or kind == nil or kind == "unknown" then
      kind = (vim.uv.fs_stat(join(dir, name)) or {}).type
    end
    if kind == "directory" then
      if name:sub(1, 1) ~= "." and name:sub(1, 1) ~= "$" then dirs[#dirs + 1] = name end
    elseif name:lower():match("%.tex$") then
      tex[#tex + 1] = name
    end
  end
  table.sort(dirs, function(a, b) return a:lower() < b:lower() end)
  table.sort(tex)
  return dirs, tex
end

--- Every project we know of, most recently edited first.
---@return { dir: string, recent: boolean }[]
function M.list()
  local found, seen = {}, {}
  local root, hm = norm(settings.projects_dir()), home()
  local function add(dir, recent)
    if seen[key(dir)] then return end
    seen[key(dir)] = true
    found[#found + 1] = { dir = dir, recent = recent }
  end

  -- where you recently edited a .tex file; for chapters/intro.tex that is the folder above
  for _, f in ipairs(vim.v.oldfiles) do
    if f:lower():match("%.tex$") and vim.uv.fs_stat(f) then
      local dir = norm(vim.fs.dirname(norm(f)))
      local up = norm(vim.fs.dirname(dir))
      while up ~= dir and key(up) ~= key(root) and key(up) ~= key(hm) do
        local _, tex = scan(up)
        if not tex or #tex == 0 then break end
        dir, up = up, norm(vim.fs.dirname(up))
      end
      if key(dir) ~= key(hm) and key(dir) ~= key(root) then add(dir, true) end
    end
  end

  -- a folder with a .tex file is a project; don't look for more projects inside it
  local function walk(dir, depth, top_skip)
    local dirs = scan(dir)
    for _, name in ipairs(dirs or {}) do
      if not skip[name] and not (top_skip and top_skip[name]) then
        local sub = join(dir, name)
        local _, tex = scan(sub)
        if tex and #tex > 0 then add(sub, false)
        elseif tex and depth > 1 then walk(sub, depth - 1) end
      end
    end
  end
  walk(root, 4)
  walk(hm, 1, private) -- projects made before there was a projects folder
  return found
end

--- The file to start in: main.tex, or the only file with a \documentclass, or the only .tex.
local function main_file(dir)
  local _, tex = scan(dir)
  if not tex then return nil end
  local roots = {}
  for _, name in ipairs(tex) do
    if name:lower() == "main.tex" then return join(dir, name) end
    local ok, lines = pcall(vim.fn.readfile, join(dir, name), "", 200)
    for _, l in ipairs(ok and lines or {}) do
      if l:match("^%s*\\documentclass") then roots[#roots + 1] = name break end
    end
  end
  if #roots == 1 then return join(dir, roots[1]) end
  if #tex == 1 then return join(dir, tex[1]) end
end

---@param dir string
function M.open(dir)
  dir = norm(vim.fn.fnamemodify(vim.fn.expand(dir), ":p"))
  if #dir > 1 and not dir:match("^%a:/$") then dir = dir:gsub("/$", "") end
  if vim.fn.isdirectory(dir) == 0 then
    return vim.notify("No such folder: " .. short(dir), vim.log.levels.ERROR, { title = "texvim" })
  end
  vim.cmd.cd(vim.fn.fnameescape(dir))
  local main = main_file(dir)
  if main then
    vim.cmd.edit(vim.fn.fnameescape(main))
  else
    -- opening the file tree while it is open would close it, so close it first
    for _, p in ipairs(Snacks.picker.get({ source = "explorer" })) do p:close() end
    Snacks.explorer.open({ cwd = dir }) -- several documents, or none: choose in the file tree
  end
end

--- Walk through folders: Enter goes in, "Open this folder" (the first line) opens it.
---@param dir? string
function M.browse(dir)
  dir = norm(dir or settings.projects_dir())
  if vim.fn.isdirectory(dir) == 0 then dir = home() end
  local dirs, tex = scan(dir)
  if not dirs then
    return vim.notify("Can't read " .. short(dir), vim.log.levels.WARN, { title = "texvim" })
  end
  local items = {}
  local function add(text, icon, act, note) items[#items + 1] = { text = text, icon = icon, act = act, note = note } end
  add("Open this folder", " ", function() M.open(dir) end,
    #tex > 0 and (#tex .. " .tex file" .. (#tex > 1 and "s" or "")) or "")
  local up = norm(vim.fs.dirname(dir))
  if up ~= dir then add("..", " ", function() M.browse(up) end, "up to " .. short(up)) end
  for _, name in ipairs(dirs) do
    add(name, " ", function() M.browse(join(dir, name)) end)
  end
  if key(dir) ~= key(home()) then add("Home folder", " ", function() M.browse(home()) end, short(home())) end
  if is_win and up == dir then
    for c in ("ABCDEFGHIJKLMNOPQRSTUVWXYZ"):gmatch(".") do
      local drive = c .. ":/"
      if key(drive) ~= key(dir) and vim.uv.fs_stat(drive) then
        add(drive, "󰋊 ", function() M.browse(drive) end, "drive")
      end
    end
  end
  return Snacks.picker({
    title = short(dir) .. "  (Enter: go in · Backspace: up)",
    items = items,
    layout = { preset = "select", layout = { width = 0.6, height = 0.6, max_width = 110 } },
    sort = { fields = { "score:desc", "idx" } },
    format = function(item)
      return { { item.icon, "SnacksPickerIcon" }, { item.text .. "  " }, { item.note or "", "SnacksPickerComment" } }
    end,
    confirm = function(picker, item)
      picker:close()
      if item then vim.schedule(item.act) end
    end,
    actions = {
      folder_up = function(picker)
        if picker.input:get() ~= "" then -- still deleting what you typed
          return vim.api.nvim_feedkeys(vim.keycode("<BS>"), "n", false)
        end
        picker:close()
        vim.schedule(function() M.browse(up) end)
      end,
    },
    win = { input = { keys = { ["<BS>"] = { "folder_up", mode = { "n", "i" } } } } },
  })
end

--- Search your projects by name.
function M.pick()
  local items = {}
  for _, p in ipairs(M.list()) do
    items[#items + 1] = { text = short(p.dir), dir = p.dir, recent = p.recent }
  end
  items[#items + 1] = { text = "Browse for another folder", browse = true }
  return Snacks.picker({
    title = "Open project  (Ctrl-O: browse folders)",
    items = items,
    layout = { preset = "select", layout = { width = 0.6, height = 0.6, max_width = 110 } },
    sort = { fields = { "score:desc", "idx" } },
    format = function(item)
      if item.browse then return { { " ", "SnacksPickerIcon" }, { item.text .. "…", "SnacksPickerComment" } } end
      return {
        { " ", "SnacksPickerIcon" },
        { vim.fs.basename(item.dir) .. "  ", "SnacksPickerLabel" },
        { short(vim.fs.dirname(item.dir)), "SnacksPickerComment" },
        { item.recent and "  recent" or "", "SnacksPickerDimmed" },
      }
    end,
    confirm = function(picker, item)
      picker:close()
      vim.schedule(function()
        if item and item.dir then M.open(item.dir) else M.browse() end
      end)
    end,
    actions = {
      browse = function(picker)
        picker:close()
        vim.schedule(function() M.browse() end)
      end,
    },
    win = { input = { keys = { ["<C-o>"] = { "browse", mode = { "n", "i" } } } } },
  })
end

vim.api.nvim_create_user_command("TexOpen", function(a)
  if a.args ~= "" then M.open(a.args) else M.pick() end
end, { nargs = "?", complete = "dir", desc = "Open a project folder" })

return M
