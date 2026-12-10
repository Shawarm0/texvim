-- Tree-sitter for non-TeX files only. VimTeX does LaTeX highlighting itself (and needs it for
-- math-zone detection, conceal and the i$/a$ text objects), so tex is deliberately excluded.
-- Optional: parsers are compiled from C, so they are only installed when a C compiler is there
-- (on Windows: `winget install zig.zig`, or the Visual Studio Build Tools). Without one, everything
-- still works; Markdown/Lua/YAML files just get Neovim's plain syntax highlighting.
local function has_compiler()
  for _, cc in ipairs({ "cc", "gcc", "clang", "zig", "cl" }) do
    if vim.fn.executable(cc) == 1 then return true end
  end
  return false
end

return {
  "nvim-treesitter/nvim-treesitter",
  branch = "main",
  lazy = false,
  build = function()
    if has_compiler() then vim.cmd("TSUpdate") end
  end,
  config = function()
    if has_compiler() then
      local parsers = { "bibtex", "lua", "vim", "vimdoc", "markdown", "markdown_inline", "query", "yaml", "python" }
      -- The latex parser (used by nabla.nvim equation preview, NOT for highlighting) must be
      -- generated from its grammar, which needs the tree-sitter CLI.
      if vim.fn.executable("tree-sitter") == 1 then table.insert(parsers, "latex") end
      require("nvim-treesitter").install(parsers)
    end
    vim.api.nvim_create_autocmd("FileType", {
      callback = function(args)
        if args.match == "tex" or args.match == "plaintex" then return end
        pcall(vim.treesitter.start, args.buf)
      end,
    })
  end,
}
