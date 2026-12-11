-- The texvim window: the WezTerm terminal bundled with texvim, set up to run only texvim.
-- Started as:  wezterm\wezterm-gui.exe --config-file texvim.lua start --always-new-process [-- nvim file.tex]
-- (--always-new-process keeps it apart from a WezTerm you may use yourself, with its own config.)
local wezterm = require("wezterm")

-- The install folder: where this file is (paths may contain spaces, e.g. C:\Users\First Last\...)
local app = (wezterm.config_file or ""):match("^(.*)[\\/][^\\/]*$") or wezterm.config_dir

local config = wezterm.config_builder()

config.default_prog = { app .. "\\nvim\\bin\\nvim.exe" }
config.set_environment_variables = {
  NVIM_APPNAME = "texvim", -- settings and plugins live in %LOCALAPPDATA%\texvim-data
  XDG_CONFIG_HOME = app .. "\\config", -- the texvim config installed with the app
  TEXVIM_APP = "1",
  TEXVIM_HOME = app, -- the update check reads version.txt here
  -- the bundled Neovim, git (plugins), ripgrep/fd (search) and chafa (template previews) come first
  PATH = table.concat({ app .. "\\nvim\\bin", app .. "\\git\\cmd", app .. "\\tools", app .. "\\chafa",
    os.getenv("PATH") or "" }, ";"),
}
config.default_cwd = wezterm.home_dir -- (Documents may not exist, e.g. when OneDrive moved it)

-- Look: like the editor's theme, no tab bar, no padding, no update checks
config.color_scheme = "Tokyo Night"
config.font_size = 11.5 -- JetBrains Mono and the Nerd Font icons are built into WezTerm
config.hide_tab_bar_if_only_one_tab = true
config.window_padding = { left = 2, right = 2, top = 2, bottom = 0 }
config.initial_cols = 150
config.initial_rows = 42
config.audible_bell = "Disabled"
config.check_for_updates = false
config.show_update_window = false
config.exit_behavior = "Close"
config.window_close_confirmation = "AlwaysPrompt" -- closing the window would discard unsaved edits

-- The window title is set by texvim ("texvim - main.tex"); fall back to plain "texvim"
wezterm.on("format-window-title", function(tab)
  local title = tab.active_pane.title
  if title == "" or title:match("nvim%.exe$") then return "texvim" end
  return title
end)

return config
