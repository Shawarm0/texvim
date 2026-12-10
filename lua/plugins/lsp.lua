-- LSP: texlab (completion, refs, symbols, rename, hover) + ltex_plus (grammar/spell via LanguageTool)
return {
  { "mason-org/mason.nvim", cmd = "Mason", opts = { ui = { border = "rounded" } } },
  {
    "WhoIsSethDaniel/mason-tool-installer.nvim",
    dependencies = { "mason-org/mason.nvim" },
    opts = { ensure_installed = { "texlab", "ltex-ls-plus", "lua-language-server", "latexindent", "tex-fmt", "stylua" } },
  },
  {
    "mason-org/mason-lspconfig.nvim",
    dependencies = { "mason-org/mason.nvim", "neovim/nvim-lspconfig" },
    opts = { ensure_installed = { "texlab", "ltex_plus", "lua_ls" }, automatic_enable = true },
  },
  {
    "neovim/nvim-lspconfig",
    config = function()
      vim.lsp.config("texlab", {
        settings = {
          texlab = {
            build = { onSave = false }, -- VimTeX compiles
            forwardSearch = { executable = nil }, -- VimTeX views
            chktex = { onOpenAndSave = false, onEdit = false }, -- nvim-lint runs chktex
            latexFormatter = "latexindent",
            bibtexFormatter = "texlab",
          },
        },
      })

      local ltex = require("texvim.ltex") -- code-action handlers (disable rule / hide false positive)
      vim.lsp.config("ltex_plus", {
        filetypes = { "tex", "bib", "markdown" },
        settings = {
          ltex = ltex.merge({
            enabled = { "latex", "tex", "bib", "markdown" },
            language = "en-US",
            checkFrequency = "save", -- auto-save makes this ~1s after you stop typing
            additionalRules = { enablePickyRules = false },
            -- Spelling is done by Neovim's built-in spellchecker (instant, like Overleaf: red underline,
            -- z= suggestions, zg add word). LTeX only does grammar/style, shown as subtle hints.
            disabledRules = { ["en-US"] = { "MORFOLOGIK_RULE_EN_US" } },
            diagnosticSeverity = "hint",
            ["ltex-ls"] = { logLevel = "severe" }, -- otherwise it floods lsp.log with debug output
            latex = { environments = { lstlisting = "ignore", minted = "ignore", verbatim = "ignore" } },
          }),
        },
        on_attach = function(client)
          -- Underline only (no end-of-line text), so grammar hints never clutter the page
          vim.diagnostic.config({ virtual_text = false, signs = false },
            vim.lsp.diagnostic.get_namespace(client.id))
        end,
      })

      vim.lsp.config("lua_ls", {
        settings = { Lua = { diagnostics = { globals = { "vim", "Snacks" } } } },
      })

      vim.diagnostic.config({
        severity_sort = true,
        virtual_text = { spacing = 2, prefix = "●" },
        float = { border = "rounded", source = true },
        signs = {
          text = {
            [vim.diagnostic.severity.ERROR] = " ",
            [vim.diagnostic.severity.WARN] = " ",
            [vim.diagnostic.severity.INFO] = " ",
            [vim.diagnostic.severity.HINT] = " ",
          },
        },
      })

      vim.api.nvim_create_autocmd("LspAttach", {
        callback = function(ev)
          local map = function(lhs, rhs, desc)
            vim.keymap.set("n", lhs, rhs, { buffer = ev.buf, desc = desc })
          end
          map("gd", function() Snacks.picker.lsp_definitions() end, "Goto definition")
          map("gr", function() Snacks.picker.lsp_references() end, "References")
          map("K", vim.lsp.buf.hover, "Hover")
          map("<leader>ca", vim.lsp.buf.code_action, "Code action")
          map("<leader>cr", vim.lsp.buf.rename, "Rename (labels, commands)")
          map("<leader>ss", function() Snacks.picker.lsp_symbols() end, "Document symbols")
          map("<leader>cE", "<cmd>LspTexlabChangeEnvironment<cr>", "Change environment (texlab)")
          map("<leader>ug", function()
            local on = #vim.lsp.get_clients({ name = "ltex_plus" }) > 0
            vim.lsp.enable("ltex_plus", not on)
            vim.notify("Grammar check (LTeX): " .. (on and "off" or "on"))
          end, "Toggle grammar check")
        end,
      })
    end,
  },
}
