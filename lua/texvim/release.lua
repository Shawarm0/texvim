-- Let go of a folder before it is deleted from the file explorer.
-- Windows refuses to delete (or move) a folder that a program is still using, and for a project
-- you have open that is texvim itself: Neovim's working folder (set by :TexNew), VimTeX's
-- continuous compiler (latexmk runs in it), and the language servers started from it.
local M = {}

local is_win = vim.fn.has("win32") == 1

--- Every process started by this Neovim, children of children included.
local function descendants()
  local all, queue = {}, { vim.fn.getpid() }
  while #queue > 0 do
    local pid = table.remove(queue)
    local ok, kids = pcall(vim.api.nvim_get_proc_children, pid)
    for _, k in ipairs(ok and kids or {}) do
      if not all[k] then all[k] = true; queue[#queue + 1] = k end
    end
  end
  return all
end

local function norm(p)
  p = vim.fs.normalize(vim.fn.fnamemodify(p, ":p")):gsub("/$", "")
  return is_win and p:lower() or p
end

--- Stop what keeps `path` busy: compilers, language servers and buffers inside it, and the
--- working folder if it is inside it.
---@param path string
function M.release(path)
  local root = norm(path)
  local function inside(p)
    if not p or p == "" then return false end
    p = norm(p)
    return p == root or p:sub(1, #root + 1) == root .. "/"
  end

  local busy = false
  local before = is_win and descendants() or {}
  -- the explorer's change watchers on folders inside it (an open watch locks a folder on Windows)
  local okw, watch = pcall(require, "snacks.explorer.watch")
  if okw and type(watch._watches) == "table" then
    for p in pairs(vim.deepcopy(watch._watches)) do
      if inside(p) then pcall(watch.stop, p) end
    end
  end
  -- VimTeX's compiler (latexmk -pvc) and the buffers of files in the folder
  local clients = {}
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(b)
    if vim.api.nvim_buf_is_loaded(b) and inside(name) then
      busy = true
      if vim.bo[b].filetype == "tex" then
        pcall(vim.api.nvim_buf_call, b, function() vim.cmd("silent! VimtexStop") end)
      end
      for _, c in ipairs(vim.lsp.get_clients({ bufnr = b })) do clients[c.id] = c end
    end
  end
  -- language servers serving that folder
  for _, c in ipairs(vim.lsp.get_clients()) do
    if inside(c.root_dir) then clients[c.id] = c end
  end
  for _, c in pairs(clients) do
    busy = true
    pcall(function() c:stop(true) end)
  end
  -- Neovim's own working folder
  if inside(vim.fn.getcwd(-1, -1)) then
    busy = true
    vim.fn.chdir(vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(path, ":p")):gsub("/$", "")), "global")
  end
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if inside(vim.api.nvim_buf_get_name(b)) then pcall(Snacks.bufdelete, { buf = b, force = true }) end
  end
  -- give the stopped processes a moment to exit and close their files
  if busy then vim.wait(is_win and 800 or 100) end
  -- Windows: stopping a language server or latexmk ends the launcher (a .cmd shim, perl...) but
  -- not the programs it started (texlab.exe, java.exe, pdflatex.exe), which keep the folder busy.
  -- They are the ones that were ours before and now have no parent here: end them.
  if is_win and busy then
    local now = descendants()
    for pid in pairs(before) do
      if not now[pid] and vim.api.nvim_get_proc(pid) then
        vim.system({ "taskkill", "/F", "/T", "/PID", tostring(pid) }):wait(3000)
      end
    end
    vim.wait(300)
  end
end

--- Make the Snacks explorer release a folder before deleting it.
function M.setup()
  local ok, actions = pcall(require, "snacks.explorer.actions")
  if not ok or type(actions.trash) ~= "function" or actions._texvim_release then return end
  local trash = actions.trash
  actions.trash = function(path)
    pcall(M.release, path)
    return trash(path)
  end
  actions._texvim_release = true
end

return M
