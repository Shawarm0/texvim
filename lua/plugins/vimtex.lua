-- VimTeX: compilation (latexmk, continuous), PDF viewing + SyncTeX, TOC, motions, text objects.
-- Must NOT be lazy-loaded (inverse search from the PDF viewer needs :VimtexInverseSearch at startup).
return {
  "lervag/vimtex",
  lazy = false,
  init = function()
    -- Viewer: TexView, the built-in flicker-free PDF viewer (lua/texvim/viewer.lua, viewer/*.swift).
    -- <leader>lv = forward search; double-click in the PDF = jump to the source line.
    require("texvim.viewer").setup_vimtex()

    -- Compiler: latexmk in continuous mode ("live" LaTeX: recompiles on every save)
    vim.g.vimtex_compiler_method = "latexmk"
    vim.g.vimtex_compiler_latexmk = {
      aux_dir = ".aux",
      callback = 1,
      continuous = 1,
      executable = "latexmk",
      -- Same spirit as Overleaf's build: nonstop, keep going past errors (-f) so a PDF is always produced
      options = {
        "-verbose", "-file-line-error", "-synctex=1", "-interaction=nonstopmode", "-f",
        -- texvim's latexmkrc: real spaces in the PDF, so copy/search work in TexView. VimTeX pastes
        -- these options into a shell command as they are, so the path must be quoted (spaces in
        -- e.g. C:/Users/First Last/...): double quotes for Windows' cmd, the shell's quoting elsewhere.
        "-r", (function()
          local rc = vim.fs.normalize(vim.fn.stdpath("config") .. "/latexmkrc")
          return vim.fn.has("win32") == 1 and ('"' .. rc .. '"') or vim.fn.shellescape(rc)
        end)(),
      },
    }
    -- Default engine is pdflatex; override per file with `%! TeX program = lualatex`
    vim.g.vimtex_compiler_latexmk_engines = { _ = "-pdf" }

    -- Quiet like Overleaf: never pop windows/messages while typing. Errors appear inline + in the
    -- statusline; open the full list with <leader>le.
    vim.g.vimtex_compiler_silent = 1
    vim.g.vimtex_quickfix_mode = 0
    vim.g.vimtex_quickfix_open_on_warning = 0
    vim.g.vimtex_quickfix_ignore_filters = {
      "Underfull", "Overfull", "specifier changed to", "Token not allowed in a PDF string",
    }

    -- Pretty conceal for math (toggle with <leader>uc)
    vim.g.vimtex_syntax_conceal = {
      accents = 1, ligatures = 1, cites = 1, fancy = 1, spacing = 1, greek = 1,
      math_bounds = 0, math_delimiters = 1, math_fracs = 1, math_super_sub = 1,
      math_symbols = 1, sections = 0, styles = 1,
    }

    vim.g.vimtex_toc_config = { split_pos = "vert rightbelow", split_width = 35, show_help = 0 }
    vim.g.vimtex_mappings_enabled = 1
    vim.g.vimtex_imaps_enabled = 0 -- LuaSnip handles math shortcuts
    vim.g.vimtex_doc_handlers = { "vimtex#doc#handlers#texdoc" }
  end,
  config = function() require("texvim.live") end,
  keys = {
    { "<leader>ua", function() require("texvim.live").toggle_autosave() end, desc = "Toggle auto-save (live compile)" },
    -- Mirrors of VimTeX's \l* maps under <leader>l for discoverability
    { "<leader>ll", "<cmd>VimtexCompile<cr>", desc = "Compile (toggle live)", ft = "tex" },
    { "<leader>lv", function() require("texvim.viewer").view() end, desc = "View PDF / forward search", ft = "tex" },
    { "<leader>lt", "<cmd>VimtexTocToggle<cr>", desc = "Table of contents", ft = "tex" },
    { "<leader>le", "<cmd>VimtexErrors<cr>", desc = "Errors & warnings (log)", ft = "tex" },
    { "<leader>lc", "<cmd>VimtexClean<cr>", desc = "Clean aux files", ft = "tex" },
    { "<leader>lC", "<cmd>VimtexClean!<cr>", desc = "Clean all (incl. PDF)", ft = "tex" },
    { "<leader>lk", "<cmd>VimtexStop<cr>", desc = "Stop compiler", ft = "tex" },
    { "<leader>ls", "<cmd>VimtexStatus<cr>", desc = "Compiler status", ft = "tex" },
    { "<leader>li", "<cmd>VimtexInfo<cr>", desc = "VimTeX info", ft = "tex" },
    { "<leader>lw", "<cmd>VimtexCountWords<cr>", desc = "Word count (texcount)", ft = "tex" },
    { "<leader>lo", "<cmd>VimtexCompileOutput<cr>", desc = "Compiler output", ft = "tex" },
    { "<leader>lm", "<cmd>VimtexToggleMain<cr>", desc = "Toggle main file", ft = "tex" },
    { "<leader>ld", "<cmd>VimtexDocPackage<cr>", desc = "Package docs (texdoc)", ft = "tex" },
  },
}
