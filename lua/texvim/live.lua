-- Overleaf-style behaviour on top of VimTeX:
--   * auto-save while you type  -> latexmk (continuous) recompiles -> TexView reloads (no flash)
--   * compile starts automatically when you open a document
--   * compile errors/warnings show inline (like Overleaf's gutter markers) instead of popping windows
--   * PDF reloads even when the compile had errors (Overleaf shows the PDF anyway)
--   * real word count via texcount after each compile
local M = {}

M.ns = vim.api.nvim_create_namespace("texvim_compile")
local aug = vim.api.nvim_create_augroup("texvim_live", { clear = true })

vim.g.texvim_autosave = vim.g.texvim_autosave ~= false
vim.g.texvim_autocompile = vim.g.texvim_autocompile ~= false

local AUTOSAVE_FT = { tex = true, bib = true, plaintex = true }
local AUTOSAVE_EXT = { tex = true, bib = true, sty = true, cls = true, tikz = true }

---------------------------------------------------------------------------
-- Auto-save (debounced)
---------------------------------------------------------------------------
local timer = assert(vim.uv.new_timer())

local function should_autosave(buf)
  if not vim.g.texvim_autosave or not vim.api.nvim_buf_is_valid(buf) then return false end
  local bo = vim.bo[buf]
  if bo.buftype ~= "" or not bo.modifiable or bo.readonly or not bo.modified then return false end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then return false end
  return AUTOSAVE_FT[bo.filetype] or AUTOSAVE_EXT[vim.fn.fnamemodify(name, ":e")] or false
end

local function save(buf)
  if not should_autosave(buf) then return end
  -- Normal write (LSPs get didSave, latexmk sees the change); flag lets format-on-save skip auto-saves
  vim.b[buf].texvim_autosaving = true
  vim.api.nvim_buf_call(buf, function() vim.cmd("silent! lockmarks update") end)
  vim.b[buf].texvim_autosaving = false
end

local function save_after(buf, ms)
  timer:stop()
  timer:start(ms, 0, vim.schedule_wrap(function() save(buf) end))
end

vim.api.nvim_create_autocmd({ "InsertLeave", "TextChanged" }, {
  group = aug,
  callback = function(ev) save_after(ev.buf, 300) end,
})
vim.api.nvim_create_autocmd("TextChangedI", {
  group = aug,
  callback = function(ev) save_after(ev.buf, 1200) end, -- pause typing ~1s -> recompile
})
vim.api.nvim_create_autocmd({ "BufLeave", "FocusLost", "VimLeavePre" }, {
  group = aug,
  callback = function(ev) timer:stop(); save(ev.buf) end,
})

---------------------------------------------------------------------------
-- Auto-start the continuous compiler (only for real, compileable documents)
---------------------------------------------------------------------------
local function start_if_possible()
  if not vim.g.texvim_autocompile or vim.b.vimtex == nil then return end
  if vim.fn.filereadable(vim.fn.expand("%:p")) == 0 then return end
  local ok, ready = pcall(vim.fn.eval,
    "b:vimtex.compiler.enabled && b:vimtex.is_compileable() && !b:vimtex.compiler.is_running()")
  if ok and ready == 1 then vim.fn["vimtex#compiler#start"]() end
end

vim.api.nvim_create_autocmd("User", {
  group = aug,
  pattern = "VimtexEventInitPost",
  callback = function() vim.schedule(start_if_possible) end,
})
-- New file: start once it has been written for the first time
vim.api.nvim_create_autocmd("BufWritePost", {
  group = aug,
  pattern = "*.tex",
  callback = function() vim.schedule(start_if_possible) end,
})

---------------------------------------------------------------------------
-- Compile log -> inline diagnostics (no quickfix pop-ups)
---------------------------------------------------------------------------
local function publish()
  local qf = vim.fn.getqflist({ title = 1, items = 1 })
  if not tostring(qf.title or ""):match("VimTeX") then return end
  vim.diagnostic.reset(M.ns)
  local per_buf = {}
  for _, it in ipairs(qf.items) do
    if it.bufnr and it.bufnr > 0 then
      per_buf[it.bufnr] = per_buf[it.bufnr] or {}
      local t = (it.type or ""):upper()
      table.insert(per_buf[it.bufnr], {
        lnum = math.max((it.lnum or 1) - 1, 0),
        col = math.max((it.col or 1) - 1, 0),
        severity = t == "E" and vim.diagnostic.severity.ERROR
          or t == "W" and vim.diagnostic.severity.WARN
          or vim.diagnostic.severity.INFO,
        message = (it.text or ""):gsub("%s+", " "),
        source = "LaTeX",
      })
    end
  end
  for buf, diags in pairs(per_buf) do
    if vim.api.nvim_buf_is_valid(buf) then vim.diagnostic.set(M.ns, buf, diags) end
  end
end

---------------------------------------------------------------------------
-- Word count via texcount (Overleaf's "Word Count")
---------------------------------------------------------------------------
local function update_wordcount()
  local ok, main = pcall(vim.fn.eval, "b:vimtex.tex")
  if not ok or type(main) ~= "string" or vim.fn.executable("texcount") == 0 then return end
  local buf = vim.api.nvim_get_current_buf()
  vim.system({ "texcount", "-1", "-sum", "-merge", "-q", main },
    { cwd = vim.fn.fnamemodify(main, ":h"), text = true },
    vim.schedule_wrap(function(res)
      local n = res.code == 0 and tonumber((res.stdout or ""):match("^%s*(%d+)")) or nil
      if n and vim.api.nvim_buf_is_valid(buf) then
        vim.b[buf].texvim_words = n
        vim.cmd.redrawstatus()
      end
    end))
end

vim.api.nvim_create_autocmd("User", {
  group = aug,
  pattern = "VimtexEventCompileSuccess",
  callback = function()
    publish()
    update_wordcount()
    require("texvim.viewer").on_compile()
  end,
})
vim.api.nvim_create_autocmd("User", {
  group = aug,
  pattern = "VimtexEventCompileFailed",
  callback = function()
    publish()
    update_wordcount()
    -- Overleaf still shows the (partial) PDF when there are errors: reload the viewer too.
    require("texvim.viewer").on_compile()
  end,
})
vim.api.nvim_create_autocmd("User", {
  group = aug,
  pattern = "VimtexEventCompileStopped",
  callback = function()
    vim.diagnostic.reset(M.ns)
    require("texvim.viewer").on_stop()
  end,
})

---------------------------------------------------------------------------
-- Statusline helper: "● live ✓", "● live ✗ 3", "compiling…"
---------------------------------------------------------------------------
function M.status()
  local ok, st = pcall(vim.fn.eval, "b:vimtex.compiler.status")
  if not ok then return "" end
  local ok2, running = pcall(vim.fn.eval, "b:vimtex.compiler.is_running()")
  if not ok2 or running ~= 1 then return "󰅙 not compiling" end
  local errs = #vim.diagnostic.get(nil, { namespace = M.ns, severity = vim.diagnostic.severity.ERROR })
  if st == 1 then return "󰑮 compiling…" end
  if st == 3 or errs > 0 then return (" %d error%s"):format(errs, errs == 1 and "" or "s") end
  if st == 2 then return " PDF up to date" end
  return "󰑮 starting…"
end

function M.words()
  local n = vim.b.texvim_words
  return n and (n .. " words") or ""
end

---------------------------------------------------------------------------
-- Toggles
---------------------------------------------------------------------------
function M.toggle_autosave()
  vim.g.texvim_autosave = not vim.g.texvim_autosave
  vim.notify("Auto-save / live compile on typing: " .. (vim.g.texvim_autosave and "on" or "off"))
end

return M
