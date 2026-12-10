local map = vim.keymap.set

-- General (LazyVim-like)
map("n", "<Esc>", "<cmd>nohlsearch<cr>")
map({ "n", "i", "x" }, "<C-s>", "<cmd>w<cr><esc>", { desc = "Save" })
map("n", "<leader>qq", "<cmd>qa<cr>", { desc = "Quit all" })
map("n", "<C-h>", "<C-w>h", { desc = "Window left" })
map("n", "<C-j>", "<C-w>j", { desc = "Window down" })
map("n", "<C-k>", "<C-w>k", { desc = "Window up" })
map("n", "<C-l>", "<C-w>l", { desc = "Window right" })
map("n", "<S-h>", "<cmd>bprevious<cr>", { desc = "Prev buffer" })
map("n", "<S-l>", "<cmd>bnext<cr>", { desc = "Next buffer" })
map("n", "<leader>bd", function() Snacks.bufdelete() end, { desc = "Delete buffer" })
map("v", "<", "<gv")
map("v", ">", ">gv")
map("n", "j", "v:count == 0 ? 'gj' : 'j'", { expr = true, silent = true }) -- move by visual line
map("n", "k", "v:count == 0 ? 'gk' : 'k'", { expr = true, silent = true })

-- Diagnostics
map("n", "<leader>cd", vim.diagnostic.open_float, { desc = "Line diagnostics" })
map("n", "]d", function() vim.diagnostic.jump({ count = 1, float = true }) end, { desc = "Next diagnostic" })
map("n", "[d", function() vim.diagnostic.jump({ count = -1, float = true }) end, { desc = "Prev diagnostic" })

-- Spelling
map("n", "<leader>us", "<cmd>setlocal spell!<cr>", { desc = "Toggle spell" })
map("n", "<leader>uw", "<cmd>setlocal wrap!<cr>", { desc = "Toggle wrap" })
map("n", "<leader>uc", function()
  vim.wo.conceallevel = vim.wo.conceallevel == 0 and 2 or 0
end, { desc = "Toggle conceal" })

-- New project from template (picker)
map("n", "<leader>ln", function() require("texvim.templates").pick() end, { desc = "New project from template" })
