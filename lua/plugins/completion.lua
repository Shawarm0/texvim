return {
  {
    "L3MON4D3/LuaSnip",
    version = "v2.*",
    build = "make install_jsregexp",
    dependencies = { "rafamadriz/friendly-snippets" },
    config = function()
      local ls = require("luasnip")
      ls.config.setup({
        enable_autosnippets = true,
        update_events = "TextChanged,TextChangedI",
        cut_selection_keys = "<Tab>", -- select text, <Tab>, then trigger a snippet to wrap it
      })
      require("luasnip.loaders.from_vscode").lazy_load()
      require("luasnip.loaders.from_lua").lazy_load({ paths = { vim.fn.stdpath("config") .. "/luasnippets" } })
      vim.keymap.set({ "i", "s" }, "<C-j>", function() if ls.jumpable(1) then ls.jump(1) end end, { desc = "Snippet next" })
      vim.keymap.set({ "i", "s" }, "<C-k>", function() if ls.jumpable(-1) then ls.jump(-1) end end, { desc = "Snippet prev" })
    end,
  },
  {
    -- Gilles Castel-style math autosnippets (mk, dm, //, sr, ...), math-zone aware via VimTeX
    "iurimateus/luasnip-latex-snippets.nvim",
    ft = { "tex", "markdown" },
    dependencies = { "L3MON4D3/LuaSnip", "lervag/vimtex" },
    config = function()
      local pack = require("luasnip-latex-snippets")
      -- These pack autosnippets fire at the start of a line on common English prefixes
      -- ("alive", "beginning"...). Drop them; `ali`/`beg`/`fig`/... remain as normal snippets
      -- you pick from the completion menu. (The pack adds its snippets on FileType, so hook that.)
      local setup_tex = pack.setup_tex
      pack.setup_tex = function(...)
        setup_tex(...)
        local unsafe = { ali = true, beg = true, bigfun = true }
        for _, snip in ipairs(require("luasnip").get_snippets("tex", { type = "autosnippets" })) do
          if unsafe[snip.trigger] then snip:invalidate() end
        end
        require("luasnip").refresh_notify("tex")
      end
      pack.setup({ use_treesitter = false, allow_on_markdown = true })
    end,
  },
  {
    "saghen/blink.cmp",
    version = "1.*",
    event = { "InsertEnter", "CmdlineEnter" },
    dependencies = { "L3MON4D3/LuaSnip" },
    opts = {
      -- Overleaf-like: Enter/Tab accept the highlighted suggestion; in plain prose nothing is
      -- pre-highlighted, so Enter always just makes a new line.
      keymap = {
        preset = "none",
        ["<C-space>"] = { "show", "show_documentation", "hide_documentation" },
        ["<C-e>"] = { "hide", "fallback" },
        ["<CR>"] = { "accept", "fallback" },
        ["<Tab>"] = { "select_and_accept", "snippet_forward", "fallback" },
        ["<S-Tab>"] = { "snippet_backward", "fallback" },
        ["<Up>"] = { "select_prev", "fallback" },
        ["<Down>"] = { "select_next", "fallback" },
        ["<C-p>"] = { "select_prev", "fallback_to_mappings" },
        ["<C-n>"] = { "select_next", "fallback_to_mappings" },
        ["<C-b>"] = { "scroll_documentation_up", "fallback" },
        ["<C-f>"] = { "scroll_documentation_down", "fallback" },
      },
      appearance = { nerd_font_variant = "mono" },
      snippets = { preset = "luasnip" },
      completion = {
        list = {
          selection = {
            auto_insert = false,
            preselect = function(ctx)
              if vim.bo.filetype ~= "tex" then return true end
              local before = ctx.line:sub(1, ctx.cursor[2])
              if before:match("\\%a*$") then return true end -- typing a \command
              -- inside the {…} of commands that take keys/labels/names (\cite{, \ref{, \begin{, …)
              local cmd = before:match("\\(%a+)%*?%b[]{[^{}]*$") or before:match("\\(%a+)%*?{[^{}]*$")
              if not cmd then return false end
              if cmd:match("cite") or cmd:match("ref$") or cmd:match("^ref") then return true end
              return vim.list_contains({ "begin", "end", "usepackage", "RequirePackage", "documentclass",
                "input", "include", "includegraphics", "bibliography", "addbibresource", "label",
                "includeonly", "subfile", "usetikzlibrary" }, cmd)
            end,
          },
        },
        documentation = { auto_show = true, auto_show_delay_ms = 250 },
        menu = { border = "rounded" },
      },
      signature = { enabled = true },
      sources = {
        default = { "lsp", "path", "snippets", "buffer" },
        -- TeX: texlab gives \commands, environments, \cite keys, \ref labels, packages, file paths;
        -- no buffer-word popups while writing prose (like Overleaf).
        per_filetype = { tex = { "lsp", "snippets" }, bib = { "lsp", "path" } },
        providers = {
          snippets = { min_keyword_length = 2 },
        },
      },
      cmdline = { enabled = true },
      fuzzy = { implementation = "prefer_rust_with_warning" },
    },
    opts_extend = { "sources.default" },
  },
  {
    "windwp/nvim-autopairs",
    event = "InsertEnter",
    config = function()
      local npairs = require("nvim-autopairs")
      npairs.setup({ check_ts = false })
      -- LaTeX quotes are ``like this'' -- don't auto-pair ` or ' in TeX files
      for _, ch in ipairs({ "`", "'" }) do
        for _, rule in ipairs(npairs.get_rules(ch)) do
          rule.not_filetypes = vim.list_extend(rule.not_filetypes or {}, { "tex", "plaintex", "bib" })
        end
      end
      npairs.force_attach() -- rules are cached per buffer; refresh the one we're typing in
    end,
  },
}
