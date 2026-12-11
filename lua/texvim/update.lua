-- Updates for the installed Windows app (texvim-setup.exe).
-- * Once a day, in the background, texvim asks GitHub for the latest release and, if it is newer
--   than the installed version (version.txt in the install folder), says so.
-- * :TexUpdate downloads that release's texvim-setup.exe, saves your files, closes texvim and runs
--   the installer, which updates in place (settings, plugins and highlights are kept) and opens
--   texvim again.
-- From a git clone (macOS, Linux, Windows), :TexUpdate pulls the latest config instead.
local M = {}

M.repo = vim.g.texvim_repo or "Shawarm0/texvim"
local state_file = vim.fn.stdpath("data") .. "/texvim-update.json"
local DAY = 24 * 60 * 60

local function notify(msg, level) vim.notify(msg, level or vim.log.levels.INFO, { title = "texvim" }) end

--- The installed app's folder (set by the texvim window and bin\texvim.cmd), or nil.
local function home()
  local h = vim.env.TEXVIM_HOME
  if h and vim.fn.filereadable(h .. "/version.txt") == 1 then return h end
end

--- Installed version, e.g. "0.1.1" (nil outside the installed app).
function M.current()
  local h = home()
  if not h then return nil end
  return vim.trim(table.concat(vim.fn.readfile(h .. "/version.txt"), ""))
end

--- {major, minor, patch} from "v0.2.0" / "0.2.0"; nil for development builds.
local function parse(v)
  if not v or v:find("dev") then return nil end
  local a, b, c = v:match("^v?(%d+)%.(%d+)%.?(%d*)")
  if not a then return nil end
  return { tonumber(a), tonumber(b), tonumber(c) or 0 }
end

local function newer(latest, current)
  local l, c = parse(latest), parse(current)
  if not (l and c) then return false end
  for i = 1, 3 do
    if l[i] ~= c[i] then return l[i] > c[i] end
  end
  return false
end

local function read_state()
  local ok, data = pcall(function() return vim.json.decode(table.concat(vim.fn.readfile(state_file), "\n")) end)
  return ok and type(data) == "table" and data or {}
end

local function write_state(s)
  pcall(vim.fn.writefile, { vim.json.encode(s) }, state_file)
end

--- Ask GitHub for the latest release. cb(release or nil, error message or nil)
local function latest_release(cb)
  vim.system({ "curl", "-fsSL", "--max-time", "15", "-H", "Accept: application/vnd.github+json",
    "https://api.github.com/repos/" .. M.repo .. "/releases/latest" }, { text = true }, vim.schedule_wrap(function(r)
    if r.code ~= 0 then
      return cb(nil, "couldn't reach GitHub releases for " .. M.repo ..
        " (offline, or the repository is private)")
    end
    local ok, rel = pcall(vim.json.decode, r.stdout)
    if not ok or type(rel) ~= "table" or not rel.tag_name then return cb(nil, "unexpected answer from GitHub") end
    for _, a in ipairs(rel.assets or {}) do
      if a.name == "texvim-setup.exe" then rel.setup_url = a.browser_download_url end
    end
    cb(rel)
  end))
end

--- Background check (on start): at most once a day; tells you when a newer version is out.
function M.check(force)
  local current = M.current()
  if not current or not parse(current) then return end
  local s = read_state()
  if not force and s.checked and os.time() - s.checked < DAY then
    if s.latest and newer(s.latest, current) then
      notify(("texvim %s is available (you have %s). Run :TexUpdate to install it."):format(s.latest:gsub("^v", ""), current))
    end
    return
  end
  latest_release(function(rel, err)
    if not rel then
      if force then notify(err, vim.log.levels.WARN) end
      return
    end
    write_state({ checked = os.time(), latest = rel.tag_name })
    if newer(rel.tag_name, current) then
      notify(("texvim %s is available (you have %s). Run :TexUpdate to install it."):format(rel.tag_name:gsub("^v", ""), current))
    elseif force then
      notify("texvim " .. current .. " is the latest version.")
    end
  end)
end

--- :TexUpdate
function M.update()
  local current = M.current()
  if not current then
    -- not the installed app: a git clone of the config
    local cfg = vim.fn.stdpath("config")
    if vim.fn.isdirectory(cfg .. "/.git") == 0 then
      return notify("Update texvim by downloading the latest release from github.com/" .. M.repo, vim.log.levels.WARN)
    end
    notify("Updating the config with git pull...")
    vim.system({ "git", "-C", cfg, "pull", "--ff-only" }, { text = true }, vim.schedule_wrap(function(r)
      if r.code == 0 then
        notify(vim.trim(r.stdout) .. "\nRestart texvim to use it; :Lazy update updates the plugins.")
      else
        notify("git pull failed:\n" .. vim.trim(r.stderr), vim.log.levels.ERROR)
      end
    end))
    return
  end

  notify("Checking for a new version...")
  latest_release(function(rel, err)
    if not rel then return notify(err, vim.log.levels.WARN) end
    write_state({ checked = os.time(), latest = rel.tag_name })
    if not newer(rel.tag_name, current) then return notify("texvim " .. current .. " is the latest version.") end
    if not rel.setup_url then return notify("Release " .. rel.tag_name .. " has no texvim-setup.exe", vim.log.levels.ERROR) end
    local version = rel.tag_name:gsub("^v", "")
    local unsaved = vim.tbl_filter(function(b) return vim.bo[b].modified end, vim.api.nvim_list_bufs())
    local q = ("Update texvim %s → %s? texvim closes while it updates and opens again afterwards."):format(current, version)
    if #unsaved > 0 then q = q .. " Your " .. #unsaved .. " unsaved file(s) will be saved first." end
    vim.ui.select({ "Update now", "Not now" }, { prompt = q }, function(choice)
      if choice ~= "Update now" then return end
      local exe = vim.fn.tempname() .. "-texvim-setup-" .. version .. ".exe"
      notify("Downloading texvim " .. version .. "...")
      vim.system({ "curl", "-fsSL", "--max-time", "600", "-o", exe, rel.setup_url }, {}, vim.schedule_wrap(function(r)
        if r.code ~= 0 or vim.fn.getfsize(exe) < 1000000 then
          return notify("The download failed; try again later, or get it from github.com/" .. M.repo .. "/releases",
            vim.log.levels.ERROR)
        end
        vim.cmd("silent! wall")
        -- the installer runs on its own (it closes this texvim, updates, then opens texvim again)
        vim.system({ exe, "/SILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/RELAUNCH=1" }, { detach = true })
        vim.defer_fn(function() vim.cmd("qa!") end, 300)
      end))
    end)
  end)
end

function M.setup()
  vim.api.nvim_create_user_command("TexUpdate", M.update, { desc = "Update texvim to the latest release" })
  vim.api.nvim_create_user_command("TexCheckUpdate", function() M.check(true) end, { desc = "Check for a new texvim version" })
  if M.current() then
    vim.defer_fn(function() M.check(false) end, 4000)
  end
end

return M
