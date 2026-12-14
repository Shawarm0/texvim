return {
  { "folke/tokyonight.nvim", lazy = false, priority = 1000,
    config = function() require("tokyonight").setup({ style = "night" }); vim.cmd.colorscheme("tokyonight") end },
  { "nvim-tree/nvim-web-devicons", lazy = true },

  {
    "folke/snacks.nvim",
    priority = 1000,
    lazy = false,
    opts = {
      bigfile = { enabled = true },
      notifier = { enabled = true },
      input = { enabled = true },
      indent = { enabled = true },
      scope = { enabled = true },
      words = { enabled = true },
      quickfile = { enabled = true },
      statuscolumn = { enabled = true },
      explorer = { enabled = true },
      picker = { enabled = true, sources = { explorer = { hidden = true, ignored = false } } },
      terminal = { enabled = true },
      lazygit = { enabled = true },
      dashboard = {
        enabled = true,
        preset = {
          header = [[
████████╗███████╗██╗  ██╗██╗   ██╗██╗███╗   ███╗
╚══██╔══╝██╔════╝╚██╗██╔╝██║   ██║██║████╗ ████║
   ██║   █████╗   ╚███╔╝ ██║   ██║██║██╔████╔██║
   ██║   ██╔══╝   ██╔██╗ ╚██╗ ██╔╝██║██║╚██╔╝██║
   ██║   ███████╗██╔╝ ██╗ ╚████╔╝ ██║██║ ╚═╝ ██║
   ╚═╝   ╚══════╝╚═╝  ╚═╝  ╚═══╝  ╚═╝╚═╝     ╚═╝]],
          keys = {
            { icon = " ", key = "n", desc = "New project from template", action = ":TexNew" },
            { icon = " ", key = "p", desc = "Open project", action = ":TexOpen" },
            { icon = " ", key = "o", desc = "Browse folders", action = ":lua require('texvim.projects').browse()" },
            { icon = " ", key = "f", desc = "Find file", action = ":lua Snacks.picker.files()" },
            { icon = " ", key = "r", desc = "Recent files", action = ":lua Snacks.picker.recent()" },
            { icon = " ", key = "g", desc = "Grep", action = ":lua Snacks.picker.grep()" },
            { icon = " ", key = "t", desc = "Terminal", action = ":lua Snacks.terminal()" },
            { icon = " ", key = "c", desc = "Config", action = ":lua Snacks.picker.files({ cwd = vim.fn.stdpath('config') })" },
            { icon = "󰒲 ", key = "l", desc = "Lazy", action = ":Lazy" },
            { icon = " ", key = "m", desc = "Mason", action = ":Mason" },
            { icon = " ", key = "q", desc = "Quit", action = ":qa" },
          },
        },
      },
    },
    keys = {
      { "<leader><space>", function() Snacks.picker.smart() end, desc = "Smart find files" },
      { "<leader>e", function() Snacks.explorer() end, desc = "File explorer" },
      { "<leader>ff", function() Snacks.picker.files() end, desc = "Find files" },
      { "<leader>fr", function() Snacks.picker.recent() end, desc = "Recent files" },
      { "<leader>fp", function() require("texvim.projects").pick() end, desc = "Open project" },
      { "<leader>fo", function() require("texvim.projects").browse() end, desc = "Browse folders" },
      { "<leader>t", function() Snacks.terminal() end, desc = "Terminal" },
      { "<leader>fb", function() Snacks.picker.buffers() end, desc = "Buffers" },
      { "<leader>fc", function() Snacks.picker.files({ cwd = vim.fn.stdpath("config") }) end, desc = "Config files" },
      { "<leader>/", function() Snacks.picker.grep() end, desc = "Grep project" },
      { "<leader>sw", function() Snacks.picker.grep_word() end, desc = "Grep word", mode = { "n", "x" } },
      { "<leader>sb", function() Snacks.picker.lines() end, desc = "Search buffer" },
      { "<leader>sd", function() Snacks.picker.diagnostics() end, desc = "Diagnostics" },
      { "<leader>sk", function() Snacks.picker.keymaps() end, desc = "Keymaps" },
      { "<leader>sh", function() Snacks.picker.help() end, desc = "Help" },
      { "<leader>sq", function() Snacks.picker.qflist() end, desc = "Quickfix" },
      { "<leader>s=", function() Snacks.picker.spelling() end, desc = "Spelling suggestions" },
      { "<leader>gg", function() Snacks.lazygit() end, desc = "Lazygit" },
      { "<leader>gl", function() Snacks.picker.git_log() end, desc = "Git log" },
      { "<leader>gs", function() Snacks.picker.git_status() end, desc = "Git status" },
      { "<c-/>", function() Snacks.terminal() end, desc = "Terminal", mode = { "n", "t" } },
      { "<c-_>", function() Snacks.terminal() end, desc = "which_key_ignore", mode = { "n", "t" } }, -- iTerm sends C-/ as C-_
      { "<leader>n", function() Snacks.notifier.show_history() end, desc = "Notifications" },
    },
  },

  {
    "folke/which-key.nvim",
    event = "VeryLazy",
    opts = {
      preset = "helix",
      spec = {
        { "<leader>b", group = "buffer" },
        { "<leader>c", group = "code" },
        { "<leader>f", group = "find" },
        { "<leader>g", group = "git" },
        { "<leader>l", group = "LaTeX" },
        { "<leader>q", group = "quit" },
        { "<leader>s", group = "search" },
        { "<leader>u", group = "toggle" },
        { "<leader>x", group = "diagnostics" },
        { "<localleader>l", group = "VimTeX" },
      },
    },
  },

  {
    "nvim-lualine/lualine.nvim",
    event = "VeryLazy",
    opts = function()
      local live = function(fn) return function() return require("texvim.live")[fn]() end end
      local is_tex = function() return vim.bo.filetype == "tex" end
      return {
        options = { theme = "tokyonight", globalstatus = true, section_separators = "", component_separators = "│" },
        sections = {
          lualine_c = { { "filename", path = 1 } },
          lualine_x = {
            { live("status"), cond = is_tex },
            { live("words"), cond = is_tex },
            "diagnostics", "filetype",
          },
        },
        extensions = { "lazy", "quickfix", "trouble" },
      }
    end,
  },

  {
    "akinsho/bufferline.nvim",
    event = "VeryLazy",
    opts = { options = { diagnostics = "nvim_lsp", always_show_bufferline = false,
      close_command = function(n) Snacks.bufdelete(n) end } },
  },
  -- Windows without fd/rg: search files in Lua instead of Windows' unrelated find.exe
  -- (after the main Snacks spec, so it adds to its options)
  {
    "folke/snacks.nvim",
    opts = function(_, opts)
      local ff = require("texvim.findfiles")
      if ff.needed() then
        opts.picker = vim.tbl_deep_extend("force", opts.picker or {}, { sources = { files = { finder = ff.finder } } })
      end
    end,
  },
}
