-- Your texvim settings, kept outside the config so updates never overwrite them:
-- stdpath("data")/texvim-settings.json (Windows: %LOCALAPPDATA%\texvim-data\texvim-settings.json)
--   author        your name, put into new documents (:TexAuthor)
--   projects_dir  where new projects go (:TexProjectsFolder)
local M = {}

M.file = vim.fn.stdpath("data") .. "/texvim-settings.json"
local cache

local function load()
  if cache then return cache end
  local ok, data = pcall(function() return vim.json.decode(table.concat(vim.fn.readfile(M.file), "\n")) end)
  cache = ok and type(data) == "table" and data or {}
  return cache
end

function M.get(key) return load()[key] end

function M.set(key, value)
  load()[key] = value
  vim.fn.mkdir(vim.fs.dirname(M.file), "p")
  vim.fn.writefile({ vim.json.encode(cache) }, M.file)
end

--- Your Documents folder (on Windows the real one, which OneDrive may have moved).
local documents
local function documents_dir()
  if documents then return documents end
  local home = vim.fs.normalize(vim.uv.os_homedir() or "~")
  documents = home
  if vim.fn.has("win32") == 1 then
    local r = vim.system({ "powershell.exe", "-NoProfile", "-NonInteractive", "-Command",
      "[Environment]::GetFolderPath('MyDocuments')" }, { text = true }):wait(5000)
    local d = vim.trim(r.stdout or "")
    if r.code == 0 and d ~= "" and vim.fn.isdirectory(d) == 1 then documents = vim.fs.normalize(d) end
  elseif vim.fn.isdirectory(home .. "/Documents") == 1 then
    documents = home .. "/Documents"
  end
  return documents
end

--- Where new projects go: your setting, or Documents/LaTeX.
function M.projects_dir()
  local d = M.get("projects_dir")
  if not d or d == "" then
    d = documents_dir() .. "/LaTeX"
    M.set("projects_dir", d) -- remembered, so Documents is looked up only once
  end
  return vim.fs.normalize(vim.fn.expand(d))
end

return M
