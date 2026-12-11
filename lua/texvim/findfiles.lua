-- File search for the pickers when neither fd nor ripgrep is installed, on Windows.
-- Snacks would otherwise fall back to `find`, which on Windows is C:\Windows\System32\find.exe
-- (a text-search command, not the Unix one) and fails. The texvim installer bundles fd and rg;
-- this covers running texvim from a clone on a PC without them.
local M = {}

local skip_dirs = { [".git"] = true, [".aux"] = true, ["node_modules"] = true, [".venv"] = true, ["__pycache__"] = true }
local LIMIT = 50000

---@return boolean
function M.needed()
  if vim.fn.has("win32") == 0 then return false end
  for _, c in ipairs({ "fd", "fdfind", "rg" }) do
    if vim.fn.executable(c) == 1 then return false end
  end
  return true
end

--- A Snacks finder: every file under the picker's folder, like `fd --type f`.
function M.finder(opts, ctx)
  local cwd = vim.fs.normalize(opts and opts.cwd or vim.uv.cwd() or ".")
  local hidden = opts and opts.hidden
  return function(cb)
    local n = 0
    for rel, kind in vim.fs.dir(cwd, {
      depth = 25,
      skip = function(dir)
        local base = vim.fs.basename(dir)
        return not (skip_dirs[base] or (not hidden and base:sub(1, 1) == "."))
      end,
    }) do
      if kind == "file" or kind == "link" then
        local base = vim.fs.basename(rel)
        if hidden or base:sub(1, 1) ~= "." then
          cb({ text = rel, file = rel, cwd = cwd })
          n = n + 1
          if n >= LIMIT then return end
        end
      end
    end
  end
end

return M
