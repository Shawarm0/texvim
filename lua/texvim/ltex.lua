-- Minimal, robust handlers for LTeX+ code actions:
--   "Add to dictionary", "Disable rule", "Hide false positive"
-- Choices persist in spell/ltex.json and are merged into the server settings.
local M = {}

M.file = vim.fn.stdpath("config") .. "/spell/ltex.json"

local KEYS = { dictionary = "words", disabledRules = "ruleIds", hiddenFalsePositives = "falsePositives" }

local function read()
  local ok, data = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(M.file), "\n"))
  end)
  data = ok and type(data) == "table" and data or {}
  for k in pairs(KEYS) do data[k] = data[k] or {} end
  return data
end

local function write(data)
  vim.fn.mkdir(vim.fn.fnamemodify(M.file, ":h"), "p")
  vim.fn.writefile({ vim.json.encode(data) }, M.file)
end

--- Merge persisted entries into an ltex settings table (mutates and returns it)
function M.merge(ltex_settings, data)
  data = data or read()
  for key in pairs(KEYS) do
    ltex_settings[key] = ltex_settings[key] or {}
    for lang, list in pairs(data[key]) do
      local cur = ltex_settings[key][lang] or {}
      for _, v in ipairs(list) do
        if not vim.list_contains(cur, v) then table.insert(cur, v) end
      end
      ltex_settings[key][lang] = cur
    end
  end
  return ltex_settings
end

local function handler(key)
  return function(command, ctx)
    local arg = command.arguments and command.arguments[1] or {}
    local entries = arg[KEYS[key]] or {}
    local data = read()
    for lang, list in pairs(entries) do
      data[key][lang] = data[key][lang] or {}
      for _, v in ipairs(list) do
        if not vim.list_contains(data[key][lang], v) then table.insert(data[key][lang], v) end
      end
    end
    write(data)
    local client = vim.lsp.get_client_by_id(ctx.client_id)
    if client then
      client.settings = client.settings or {}
      client.settings.ltex = M.merge(client.settings.ltex or {}, data)
      client:notify("workspace/didChangeConfiguration", { settings = client.settings })
    end
    local what = ({ dictionary = "Added to dictionary", disabledRules = "Rule disabled",
      hiddenFalsePositives = "Hidden" })[key]
    vim.notify(what, vim.log.levels.INFO, { title = "LTeX" })
  end
end

vim.lsp.commands["_ltex.addToDictionary"] = handler("dictionary")
vim.lsp.commands["_ltex.disableRules"] = handler("disabledRules")
vim.lsp.commands["_ltex.hideFalsePositives"] = handler("hiddenFalsePositives")

return M
