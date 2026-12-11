-- LaTeX IDE for Neovim — launched with `texvim` (bin/texvim, bin/texvim.cmd; NVIM_APPNAME=nvim-latex)
-- Works on macOS, Linux and Windows. Needs Neovim 0.11+, git and a TeX distribution
-- (TeX Live, MacTeX or MiKTeX). :checkhealth texvim checks everything.
vim.g.mapleader = " "
vim.g.maplocalleader = "\\"

-- Make sure Neovim sees the TeX programs even if the shell's PATH doesn't (e.g. started from a
-- desktop shortcut, or TeX Live installed without touching PATH).
local function add_tex_to_path()
  local is_win = vim.fn.has("win32") == 1
  local sep = is_win and ";" or ":"
  local function newest(pattern)
    local found = vim.fn.glob(pattern, false, true)
    table.sort(found)
    return found[#found]
  end
  local candidates
  if vim.fn.has("mac") == 1 then
    candidates = { "/Library/TeX/texbin", newest("/usr/local/texlive/*/bin/universal-darwin") }
  elseif is_win then
    candidates = {
      newest("C:/texlive/*/bin/windows"), newest("C:/texlive/*/bin/win64"), newest("C:/texlive/*/bin/win32"),
      (vim.env.LOCALAPPDATA or "") .. "/Programs/MiKTeX/miktex/bin/x64",
      (vim.env.ProgramFiles or "C:/Program Files") .. "/MiKTeX/miktex/bin/x64",
    }
  else
    candidates = { newest("/usr/local/texlive/*/bin/*"), newest((vim.env.HOME or "") .. "/texlive/*/bin/*") }
  end
  for _, dir in pairs(candidates) do
    if dir and vim.fn.isdirectory(dir) == 1 then
      local exe = dir .. "/latexmk" .. (is_win and ".exe" or "")
      if vim.fn.filereadable(exe) == 1 then
        if not vim.env.PATH:find(dir, 1, true) then vim.env.PATH = dir .. sep .. vim.env.PATH end
        return
      end
    end
  end
end
add_tex_to_path()

-- Started from the texvim app on Windows: work in the opened file's folder (double-clicking a
-- .tex file), or else in the projects folder (Documents\LaTeX; :TexProjectsFolder changes it)
if vim.env.TEXVIM_APP then
  local dir
  if vim.fn.argc() > 0 then
    dir = vim.fn.fnamemodify(vim.fn.argv(0), ":p:h")
  else
    dir = require("texvim.settings").projects_dir()
    vim.fn.mkdir(dir, "p")
  end
  if vim.fn.isdirectory(dir) == 1 then vim.fn.chdir(dir) end
end

require("config.options")
require("config.lazy")
require("config.keymaps")
require("config.autocmds")
