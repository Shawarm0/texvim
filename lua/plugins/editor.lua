return {
  { "lewis6991/gitsigns.nvim", event = "BufReadPre", opts = {} },
  {
    "folke/trouble.nvim",
    cmd = "Trouble",
    opts = {},
    keys = {
      { "<leader>xx", "<cmd>Trouble diagnostics toggle filter.buf=0<cr>", desc = "Buffer diagnostics" },
      { "<leader>xX", "<cmd>Trouble diagnostics toggle<cr>", desc = "Project diagnostics" },
      { "<leader>xq", "<cmd>Trouble qflist toggle<cr>", desc = "Quickfix (LaTeX errors)" },
      { "<leader>cs", "<cmd>Trouble symbols toggle focus=false<cr>", desc = "Symbols outline" },
    },
  },
  { "folke/todo-comments.nvim", event = "BufReadPost", opts = {} },
  { "folke/flash.nvim", event = "VeryLazy", opts = {},
    keys = { { "s", mode = { "n", "x", "o" }, function() require("flash").jump() end, desc = "Flash" } } },
  { "echasnovski/mini.surround", event = "VeryLazy", opts = { mappings = { -- same as LazyVim (s is Flash)
    add = "gsa", delete = "gsd", find = "gsf", find_left = "gsF", highlight = "gsh", replace = "gsr", update_n_lines = "gsn" } } },
  { "echasnovski/mini.ai", event = "VeryLazy", opts = {} },
  {
    -- ASCII-art popup preview of the equation under the cursor (works in iTerm, no images needed)
    "jbyuki/nabla.nvim",
    keys = { { "<leader>lp", function() require("nabla").popup({ border = "rounded" }) end, desc = "Preview equation", ft = "tex" } },
  },
  { "folke/persistence.nvim", event = "BufReadPre", opts = {},
    keys = { { "<leader>qs", function() require("persistence").load() end, desc = "Restore session" } } },
}
