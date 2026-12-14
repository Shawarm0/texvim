# End-to-end test of texvim-setup.exe on a clean Windows machine (the GitHub workflow runs it):
# silent install into a folder with a space in its path, TeX Live, the texvim window,
# first start (plugins), every template, the PDF viewer, then uninstall.
param([Parameter(Mandatory)][string]$Setup, [string]$Tex = "recommended")
$ErrorActionPreference = "Continue"
$script:fail = @()
function Warn($msg) { Write-Host "WARN  $msg" -ForegroundColor Yellow }
function Check($cond, $msg) {
  if ($cond) { Write-Host "PASS  $msg" -ForegroundColor Green }
  else { Write-Host "FAIL  $msg" -ForegroundColor Red; $script:fail += $msg }
}
$logs = Join-Path (Get-Location) "logs"
New-Item -ItemType Directory -Force $logs | Out-Null
$app = Join-Path $env:LOCALAPPDATA "Programs\tex vim" # a space, like C:\Users\First Last\...
$Setup = (Resolve-Path $Setup).Path

Write-Host "== Install (TeX: $Tex)"
$t0 = Get-Date
$p = Start-Process $Setup -Wait -PassThru -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /DIR=`"$app`" /TEX=$Tex /TASKS=`"assoc,path`" /LOG=`"$logs\setup.log`""
Write-Host ("install took {0:n0} min" -f ((Get-Date) - $t0).TotalMinutes)
Check ($p.ExitCode -eq 0) "setup exit code 0 (got $($p.ExitCode))"
Copy-Item "$env:LOCALAPPDATA\texvim-texlive.log" $logs -ErrorAction SilentlyContinue
foreach ($f in "nvim\bin\nvim.exe", "wezterm\wezterm-gui.exe", "git\cmd\git.exe", "chafa\chafa.exe",
  "tools\rg.exe", "tools\fd.exe", "config\texvim\init.lua", "config\texvim\viewer\web\pdfjs\pdf.min.mjs", "texvim.lua", "bin\texvim.cmd", "versions.txt", "version.txt") {
  Check (Test-Path "$app\$f") "installed $f"
}
Get-Content "$app\versions.txt" -ErrorAction SilentlyContinue
Check (Test-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\texvim.lnk") "Start menu shortcut"
$assoc = (Get-ItemProperty "HKCU:\Software\Classes\texvim.tex\shell\open\command" -ErrorAction SilentlyContinue).'(default)'
Check ($assoc -like "*wezterm-gui.exe*nvim.exe*") ".tex files open with texvim"
Check ((Get-ItemProperty HKCU:\Environment).Path -like "*tex vim\bin*") "texvim command added to PATH"

Write-Host "== TeX"
$tl = Get-ChildItem "$env:SystemDrive\texlive\*\bin\windows\latexmk.exe" -ErrorAction SilentlyContinue | Select-Object -Last 1
if ($Tex -ne "skip") { Check $tl "TeX Live installed by setup" }
if ($tl) { $env:PATH = "$($tl.DirectoryName);$env:PATH" }

Write-Host "== The texvim window (WezTerm)"
$o = & "$app\wezterm\wezterm.exe" --config-file "$app\texvim.lua" show-keys 2>&1 | Out-String
Check ($LASTEXITCODE -eq 0 -and $o -notmatch "(?i)config(uration)? error") "WezTerm accepts texvim.lua"
# start the real window; inside it a headless Neovim records the environment texvim gets
$gui = Join-Path $logs "gui.txt"
$probe = "lua vim.fn.writefile({vim.env.NVIM_APPNAME or '', vim.env.TEXVIM_APP or '', vim.fn.stdpath('config'), vim.fn.exepath('git')}, [[$gui]])"
$w = Start-Process "$app\wezterm\wezterm-gui.exe" -PassThru -ArgumentList "--config-file `"$app\texvim.lua`" start --always-new-process -- `"$app\nvim\bin\nvim.exe`" --headless -c `"$probe`" -c qa!"
for ($i = 0; $i -lt 60 -and -not (Test-Path $gui); $i++) { Start-Sleep 1 }
if (Test-Path $gui) {
  $g = Get-Content $gui
  Check ($g[0] -eq "texvim" -and $g[1] -eq "1" -and $g[2] -like "*tex vim*config*texvim" -and $g[3] -like "*tex vim*git*") "texvim window starts Neovim with texvim's setup ($($g -join ' | '))"
} else {
  # CI machines may have no desktop to open a window on: report, don't fail
  Warn "the texvim window did not start Neovim within 60 s (exited: $($w.HasExited), code: $(if ($w.HasExited) { $w.ExitCode }))"
  Copy-Item "$env:LOCALAPPDATA\wezterm" "$logs\wezterm" -Recurse -ErrorAction SilentlyContinue
}
if (-not $w.HasExited) { Stop-Process $w -Force -ErrorAction SilentlyContinue }

Write-Host "== First start: plugins"
$cli = "$app\bin\texvim.cmd"
& $cli --headless "+Lazy! sync" +qa *> "$logs\lazy.log"
Check (Test-Path "$env:LOCALAPPDATA\texvim-data\lazy\vimtex") "plugins downloaded with the bundled git"

Write-Host "== Editor: templates, compile, PDF viewer"
$dir = Join-Path $env:USERPROFILE "My Projects"
$env:TEST_DIR = $dir; $env:TEST_OUT = "$logs\nvim-test.txt"; $env:TEST_LUA = Join-Path $PSScriptRoot "test.lua"
$n = Start-Process $cli -PassThru -NoNewWindow -RedirectStandardOutput "$logs\nvim.out" -RedirectStandardError "$logs\nvim.err" `
  -ArgumentList '--headless -c "lua dofile(vim.env.TEST_LUA)"'
if (-not $n.WaitForExit(900000)) { Stop-Process $n -Force; Check $false "editor test finished in 15 minutes" }
$r = @{}
Get-Content $env:TEST_OUT -ErrorAction SilentlyContinue | ForEach-Object { $k, $v = $_ -split "=", 2; $r[$k] = $v }
$r.GetEnumerator() | Sort-Object Name | ForEach-Object { Write-Host ("  {0} = {1}" -f $_.Name, $_.Value) }
Check ($r.lua_ok -eq "true") "editor test ran without a Lua error"
Check ($r.backend -eq "web") "PDF viewer: TexView Web"
Check ($r.config -like "*tex vim*config*texvim") "config loaded from the install folder"
Check ($r.templates_created -match '^(\d+)/\1$') "all templates created ($($r.templates_created))"
Check ($r.placeholders_left -eq "0") "no placeholders left in new projects"
Check ($r.exe_rg -like "*tex vim*tools*" -and $r.exe_fd -like "*tex vim*tools*") "bundled ripgrep and fd are found"
Check ([int]$r.picker_files -gt 0) "find files lists the project ($($r.picker_files) files)"
Check ([int]$r.picker_recent -gt 0) "recent files ($($r.picker_recent))"
Check ([int]$r.picker_smart -gt 0) "smart find ($($r.picker_smart))"
Check ([int]$r.picker_grep -gt 0) "grep ($($r.picker_grep) matches)"
Check ([int]$r.new_categories -ge 8) "new project shows categories ($($r.new_categories))"
Check ([int]$r.new_category_templates -ge 5) "a category lists its templates ($($r.new_category_templates))"
Check ($r.projects_article -eq "1") "open project lists a project once ($($r.projects_article))"
Check ($r.project_opened -eq "true") "opening a project sets the folder and opens main.tex"
Check ([int]$r.browse_items -gt 5) "folder browser ($($r.browse_items) entries)"
Check ([int]$r.browse_drive_items -gt 2) "folder browser at the drive root ($($r.browse_drive_items) entries)"
Check ($r.picker_errors -eq "") "no errors from the pickers $($r.picker_errors)"
if ($tl) {
  Check ($r.vimtex_compile -eq "true") "VimTeX compiles a document in a folder with a space"
  Check ($r.http_page -eq "200") "viewer page served"
  Check ($r.http_pdf -like "200 *") "PDF served ($($r.http_pdf))"
  Check ($r.http_pdf_no_token -eq "403") "PDF refused without the token"
  Check ($r.http_pdfjs -eq "200") "PDF.js served"
  Check ($r.inverse -like '*"ok":true*' -and [int]$r.inverse_line -gt 1) "double-click in the PDF jumps to the source (line $($r.inverse_line))"
  Check ($r.forward -eq "ok") "forward search"
} else { Warn "no TeX on this machine: compiling and the PDF viewer were not tested" }
if (Test-Path "$($env:TEST_OUT).health") { Get-Content "$($env:TEST_OUT).health" | Where-Object { $_ -match "OK|WARN|ERROR|^- " } }

if ($tl) {
  Write-Host "== Every template compiles"
  foreach ($t in Get-ChildItem $dir -Directory) {
    Push-Location $t.FullName
    & "$($tl.FullName)" -r "$app\config\texvim\latexmkrc" -pdf -interaction=nonstopmode -halt-on-error -auxdir=.aux -emulate-aux-dir main.tex *> "$logs\template-$($t.Name).log"
    Check ($LASTEXITCODE -eq 0 -and (Test-Path main.pdf)) "template $($t.Name)"
    Pop-Location
  }
}

Write-Host "== Deleting a project folder that a leftover program is using"
# like VimTeX's compiler after the texvim window was closed: running inside the folder, its parent gone
$busy = Join-Path $dir "busy project"
New-Item -ItemType Directory -Force $busy | Out-Null
Set-Content (Join-Path $busy "main.tex") "x"
# (-Wait would also wait for the program it starts: wait for the launcher only)
$launcher = Start-Process cmd.exe -WindowStyle Hidden -PassThru -ArgumentList "/c start `"`" /b /d `"$busy`" powershell.exe -NoProfile -Command `"Start-Sleep 600 # vimtex_compiler_callback`""
$launcher.WaitForExit(10000) | Out-Null
Start-Sleep 2
$left = @(Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like "*Start-Sleep 600 # vimtex_compiler_callback*" })
Check ($left.Count -ge 1) "a leftover program is running in the folder"
$env:BUSY = $busy
& $cli --headless -c "lua local ok, err = require('snacks.explorer.actions').trash(vim.env.BUSY); vim.fn.writefile({ tostring(ok), tostring(err) }, vim.env.TEST_OUT .. '.del'); vim.cmd('qa!')" *> "$logs\delete.log"
Get-Content "$($env:TEST_OUT).del" -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "  $_" }
Check (-not (Test-Path $busy)) "the explorer deletes the folder (to the Recycle Bin)"
$still = @(Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like "*Start-Sleep 600 # vimtex_compiler_callback*" })
Check ($still.Count -eq 0) "the leftover program was ended"

Write-Host "== Uninstall"
Get-Process nvim, wezterm-gui -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
$un = Get-ChildItem "$app\unins*.exe" | Select-Object -First 1
Start-Process $un.FullName -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART" -Wait
for ($i = 0; $i -lt 60 -and (Test-Path "$app\nvim"); $i++) { Start-Sleep 1 } # the uninstaller finishes from a copy of itself
Check (-not (Test-Path "$app\nvim")) "uninstall removes the program"
Check (-not (Test-Path "HKCU:\Software\Classes\texvim.tex")) "uninstall removes the .tex association"
Check (-not ((Get-ItemProperty HKCU:\Environment).Path -like "*tex vim\bin*")) "uninstall removes the PATH entry"
Check (-not (Test-Path "$env:LOCALAPPDATA\texvim-data\lazy")) "uninstall removes downloaded plugins"

Write-Host ""
if ($script:fail.Count) { Write-Host "$($script:fail.Count) check(s) failed:" -ForegroundColor Red; $script:fail | ForEach-Object { Write-Host "  - $_" }; exit 1 }
Write-Host "All checks passed." -ForegroundColor Green
