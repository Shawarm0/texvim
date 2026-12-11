# Collects everything texvim-setup.exe bundles into installer\build (run by the GitHub workflow):
#   nvim\     Neovim (latest stable)        wezterm\  WezTerm (latest release), with texvim's icon
#   git\      MinGit (latest)               chafa\    chafa (pinned below)
#   tools\    ripgrep and fd (latest)
#   config\   this repository, without installer\ and .github\
#   versions.txt
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$here = $PSScriptRoot
$repo = Split-Path -Parent $here
$build = Join-Path $here "build"
$tmp = Join-Path $here "build-tmp"
Remove-Item $build, $tmp -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory $build, $tmp | Out-Null
$versions = @()

$headers = @{ "User-Agent" = "texvim-build" }
if ($env:GH_TOKEN) { $headers["Authorization"] = "Bearer $env:GH_TOKEN" }
function Latest($repoName, $pattern) {
  $r = Invoke-RestMethod -Headers $headers "https://api.github.com/repos/$repoName/releases/latest"
  $a = $r.assets | Where-Object { $_.name -match $pattern } | Select-Object -First 1
  if (-not $a) { throw "No asset matching $pattern in $repoName $($r.tag_name)" }
  return @{ tag = $r.tag_name; url = $a.browser_download_url; name = $a.name }
}
# Download a zip and put its contents in build\<name> (dropping a single top-level folder)
function Unzip($url, $name) {
  Write-Host "Downloading $url"
  $zip = Join-Path $tmp "$name.zip"
  Invoke-WebRequest -UseBasicParsing -Headers @{ "User-Agent" = "texvim-build" } $url -OutFile $zip
  $x = Join-Path $tmp $name
  Expand-Archive $zip -DestinationPath $x -Force
  $items = Get-ChildItem $x
  if ($items.Count -eq 1 -and $items[0].PSIsContainer) { $x = $items[0].FullName }
  Move-Item $x (Join-Path $build $name)
}

$n = Latest "neovim/neovim" '^nvim-win64\.zip$'
Unzip $n.url "nvim"; $versions += "Neovim $($n.tag)"
if (-not (Test-Path "$build\nvim\bin\nvim.exe")) { throw "nvim.exe missing" }

$w = Latest "wezterm/wezterm" '^WezTerm-windows-.*\.zip$'
Unzip $w.url "wezterm"; $versions += "WezTerm $($w.tag)"
if (-not (Test-Path "$build\wezterm\wezterm-gui.exe")) { throw "wezterm-gui.exe missing" }

$g = Latest "git-for-windows/git" '^MinGit-[\d.]+-64-bit\.zip$'
Unzip $g.url "git"; $versions += "MinGit $($g.tag)"
if (-not (Test-Path "$build\git\cmd\git.exe")) { throw "git.exe missing" }

$chafa = "1.18.3-1"
Unzip "https://hpjansson.org/chafa/releases/static/chafa-$chafa-x86_64-windows.zip" "chafa"; $versions += "chafa $chafa"
$c = Get-ChildItem "$build\chafa" -Recurse -Filter chafa.exe | Select-Object -First 1
if (-not $c) { throw "chafa.exe missing" }
if ($c.DirectoryName -ne "$build\chafa") { Get-ChildItem $c.DirectoryName | Move-Item -Destination "$build\chafa" -Force }

# ripgrep and fd: file search and grep in the pickers (without them Snacks would fall back to
# "find", which on Windows is an unrelated built-in command)
New-Item -ItemType Directory "$build\tools" | Out-Null
foreach ($t in @(@("BurntSushi/ripgrep", "rg"), @("sharkdp/fd", "fd"))) {
  $r = Latest $t[0] '-x86_64-pc-windows-msvc\.zip$'
  Unzip $r.url $t[1]; $versions += "$($t[1]) $($r.tag)"
  $exe = Get-ChildItem "$build\$($t[1])" -Recurse -Filter "$($t[1]).exe" | Select-Object -First 1
  if (-not $exe) { throw "$($t[1]).exe missing" }
  Copy-Item $exe.FullName "$build\tools\"
  Remove-Item "$build\$($t[1])" -Recurse -Force
}

# texvim's icon on the terminal, so the window and taskbar show it
$rc = Join-Path $tmp "rcedit.exe"
Invoke-WebRequest -UseBasicParsing "https://github.com/electron/rcedit/releases/latest/download/rcedit-x64.exe" -OutFile $rc
& $rc "$build\wezterm\wezterm-gui.exe" --set-icon (Join-Path $here "texvim.ico")
if ($LASTEXITCODE -ne 0) { Write-Warning "Could not set the icon on wezterm-gui.exe" }

# The config: the files git tracks, minus the installer and CI files
Push-Location $repo
$zip = Join-Path $tmp "config.zip"
git archive --format=zip -o $zip HEAD
Pop-Location
Expand-Archive $zip -DestinationPath "$build\config" -Force
Remove-Item "$build\config\installer", "$build\config\.github" -Recurse -Force -ErrorAction SilentlyContinue
$versions += "texvim config $(git -C $repo rev-parse --short HEAD)"

Set-Content "$build\versions.txt" $versions
$versions | ForEach-Object { Write-Host $_ }
Remove-Item $tmp -Recurse -Force
