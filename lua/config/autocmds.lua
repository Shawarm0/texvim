local aug = vim.api.nvim_create_augroup("latex_ide", { clear = true })

-- Prose-friendly settings for TeX buffers
vim.api.nvim_create_autocmd("FileType", {
  group = aug,
  pattern = { "tex", "plaintex", "bib" },
  callback = function()
    vim.opt_local.wrap = true
    vim.opt_local.linebreak = true
    vim.opt_local.breakindent = true
    vim.opt_local.spell = true
    vim.opt_local.conceallevel = 2
    vim.opt_local.textwidth = 0
  end,
})

-- Highlight on yank
vim.api.nvim_create_autocmd("TextYankPost", {
  group = aug,
  callback = function() vim.hl.on_yank() end,
})

-- Restore cursor position
vim.api.nvim_create_autocmd("BufReadPost", {
  group = aug,
  callback = function(ev)
    local mark = vim.api.nvim_buf_get_mark(ev.buf, '"')
    if mark[1] > 0 and mark[1] <= vim.api.nvim_buf_line_count(ev.buf) then
      pcall(vim.api.nvim_win_set_cursor, 0, mark)
    end
  end,
})

-- Project templates + :TexNew
require("texvim.templates")
require("texvim.projects")
-- :TexUpdate, and (in the installed Windows app) a daily check for a new version
require("texvim.update").setup()
-- Deleting a folder in the explorer: first let go of it (Windows refuses to delete a folder in use)
require("texvim.release").setup()
