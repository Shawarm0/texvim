-- Run inside the installed texvim by test-windows.ps1 (CI):  texvim.cmd --headless -c "lua dofile(vim.env.TEST_LUA)"
-- Writes key=value lines to $TEST_OUT. TEST_DIR is a folder with a space in its path.
local out = {}
local function log(k, v) out[#out + 1] = k .. "=" .. tostring(v) end
local function finish()
  local msgs = vim.api.nvim_exec2("messages", { output = true }).output
  log("messages", (msgs:gsub("\r?\n", " | ")))
  vim.fn.writefile(out, vim.env.TEST_OUT)
  vim.cmd("qa!")
end

local ok, err = pcall(function()
  local dir = vim.fs.normalize(vim.env.TEST_DIR)
  log("config", vim.fn.stdpath("config"))
  log("data", vim.fn.stdpath("data"))
  log("backend", require("texvim.viewer").backend())
  for _, exe in ipairs({ "latexmk", "pdflatex", "synctex", "biber", "git", "chafa", "rg", "fd" }) do log("exe_" .. exe, vim.fn.exepath(exe)) end

  -- every template, through the same code as :TexNew
  local T = require("texvim.templates")
  local names, made, left = T.names(), 0, 0
  for _, name in ipairs(names) do
    if T.create(name, dir .. "/" .. name, { open = false }) then made = made + 1 end
    for _, f in ipairs(vim.fn.glob(dir .. "/" .. name .. "/**/*.tex", false, true)) do
      if table.concat(vim.fn.readfile(f), "\n"):find("@[A-Z]+@") then left = left + 1 end
    end
  end
  log("templates_created", made .. "/" .. #names)
  log("placeholders_left", left)

  -- the pickers: find files, recent files, grep (errors are reported through vim.notify)
  local errors, notify = {}, vim.notify
  vim.notify = function(msg, level, o)
    if level == vim.log.levels.ERROR then errors[#errors + 1] = tostring(msg):gsub("\r?\n", " ") end
    return notify(msg, level, o)
  end
  local function items_of(p) vim.wait(5000, function() return #p:items() > 0 end, 100); local n = #p:items(); p:close(); return n end
  log("picker_files", items_of(Snacks.picker.files({ cwd = dir .. "/article" })))
  vim.cmd.edit(vim.fn.fnameescape(dir .. "/report/main.tex")) -- something in the recent list
  vim.cmd.edit(vim.fn.fnameescape(dir .. "/article/main.tex"))
  log("picker_recent", items_of(Snacks.picker.recent()))
  log("picker_smart", items_of(Snacks.picker.smart({ cwd = dir .. "/article" })))
  log("picker_grep", items_of(Snacks.picker.grep({ cwd = dir .. "/article", search = "section" })))
  -- new project: categories first, then the templates in one
  local T = require("texvim.templates")
  log("new_categories", items_of(T.pick()))
  log("new_category_templates", items_of(T.pick_template("Lecture notes")))
  -- open project: listed, opened, and the folder browser (up to the drive list) works
  local P, S = require("texvim.projects"), require("texvim.settings")
  local old_file = S.file
  S.file = vim.env.TEST_OUT .. ".settings.json"
  local old_dir = S.get("projects_dir")
  S.set("projects_dir", dir)
  local listed = {}
  for _, p in ipairs(P.list()) do listed[p.dir:lower()] = (listed[p.dir:lower()] or 0) + 1 end
  log("projects_article", listed[vim.fs.normalize(dir .. "/article"):lower()] or 0)
  P.open(dir .. "/report")
  log("project_opened", vim.fs.normalize(vim.fn.getcwd()):lower() == (dir .. "/report"):lower()
    and vim.fs.basename(vim.api.nvim_buf_get_name(0)) == "main.tex")
  log("browse_items", items_of(P.browse(dir)))
  log("browse_drive_items", items_of(P.browse("C:/")))
  S.set("projects_dir", old_dir)
  S.file = old_file
  vim.cmd.cd(vim.fn.fnameescape(dir))
  vim.wait(500)
  vim.notify = notify
  log("picker_errors", table.concat(errors, " || "))

  -- open a document: VimTeX compiles it (as when you open it in texvim)
  vim.g.texview_browser = "where.exe" -- no browser window in CI
  local proj = dir .. "/article"
  vim.cmd.edit(vim.fn.fnameescape(proj .. "/main.tex"))
  vim.cmd("VimtexCompileSS")
  local pdf = proj .. "/main.pdf"
  local compiled = vim.wait(300000, function()
    return vim.fn.filereadable(pdf) == 1 and #vim.fn.glob(proj .. "/**/main.synctex.gz", true, true) > 0
  end, 500)
  log("vimtex_compile", compiled)
  if not compiled then return end

  -- the PDF viewer (TexView Web)
  local web = require("texvim.web")
  web.show(pdf, { open = true })
  vim.wait(1500)
  local url = web.url(pdf)
  log("url", url)
  local base, id, tok = url:match("^(http://[^/]+)/view/(%x+)%?t=(%x+)")
  -- asynchronous, polled with vim.wait: a blocking :wait() would stop this Neovim from
  -- answering its own viewer server
  local function curl(args)
    local out
    vim.system(vim.list_extend({ "curl.exe", "-s", "--max-time", "20" }, args), { text = true },
      function(r) out = r.stdout or "" end)
    vim.wait(30000, function() return out ~= nil end, 50)
    return vim.trim(out or "")
  end
  log("http_page", curl({ "-o", "NUL", "-w", "%{http_code}", url }))
  log("http_pdf", curl({ "-o", "NUL", "-w", "%{http_code} %{size_download}", base .. "/pdf/" .. id .. "?t=" .. tok }))
  log("http_pdf_no_token", curl({ "-o", "NUL", "-w", "%{http_code}", base .. "/pdf/" .. id }))
  log("http_pdfjs", curl({ "-o", "NUL", "-w", "%{http_code}", base .. "/app/pdfjs/pdf.min.mjs" }))

  -- double-click in the PDF -> source line (SyncTeX inverse search)
  vim.cmd("normal! gg")
  local body = curl({ "-X", "POST", "-H", "Content-Type: application/json", "-d", '{"page":1,"x":200,"y":420}',
    base .. "/api/" .. id .. "/inverse?t=" .. tok })
  vim.wait(1000)
  log("inverse", body)
  log("inverse_line", vim.fn.line("."))

  -- source line -> PDF (forward search) must not error
  vim.fn.cursor(vim.fn.search("section", "w"), 1)
  local fwd_ok, fwd_err = pcall(require("texvim.viewer").view)
  log("forward", fwd_ok and "ok" or fwd_err)

  -- :checkhealth texvim
  vim.cmd("checkhealth texvim")
  vim.wait(3000)
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[b].filetype == "checkhealth" then
      vim.fn.writefile(vim.api.nvim_buf_get_lines(b, 0, -1, false), vim.env.TEST_OUT .. ".health")
    end
  end
end)
log("lua_ok", ok and "true" or err)
finish()
