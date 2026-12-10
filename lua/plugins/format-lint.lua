return {
  {
    "stevearc/conform.nvim",
    event = "BufWritePre",
    cmd = "ConformInfo",
    keys = {
      { "<leader>cf", function() require("conform").format({ async = true }) end, mode = { "n", "v" }, desc = "Format" },
      { "<leader>uf", function()
          vim.g.autoformat = not vim.g.autoformat
          vim.notify("Format on save: " .. (vim.g.autoformat and "on" or "off"))
        end, desc = "Toggle format on save" },
    },
    init = function() vim.g.autoformat = false end, -- off by default: latexindent can be opinionated
    opts = {
      formatters_by_ft = { tex = { "latexindent" }, bib = { "latexindent" }, lua = { "stylua" } },
      formatters = { latexindent = { prepend_args = { "-l", "-g", vim.fn.has("win32") == 1 and "NUL" or "/dev/null" } } },
      format_on_save = function(buf)
        -- never reformat during live auto-saves, only on an explicit :w / <C-s>
        if vim.g.autoformat and not vim.b[buf].texvim_autosaving then
          return { timeout_ms = 3000, lsp_format = "fallback" }
        end
      end,
    },
  },
  {
    -- chktex style linting, on demand only (Overleaf doesn't run it; it's noisy by default)
    "mfussenegger/nvim-lint",
    keys = {
      { "<leader>cl", function()
          if vim.fn.executable("chktex") == 0 then return vim.notify("chktex not found", vim.log.levels.WARN) end
          require("lint").try_lint("chktex")
        end, desc = "Lint with chktex", ft = "tex" },
      { "<leader>cL", function() vim.diagnostic.reset(require("lint").get_namespace("chktex")) end,
        desc = "Clear chktex results", ft = "tex" },
    },
  },
}
