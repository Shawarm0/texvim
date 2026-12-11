# Installs TeX Live for texvim, unattended. Run by texvim-setup.exe (or by hand to retry):
#   powershell -ExecutionPolicy Bypass -File install-texlive.ps1 -Mode recommended|full
# Works around the two things that break TeX Live's own installer on many PCs:
#   * a space in the temp folder path (C:\Users\First Last\AppData\Local\Temp)
#   * a broken command-prompt AutoRun entry (prints "The system cannot find the path specified")
# Exit code 0 = TeX Live is installed and latexmk works.
param([ValidateSet("recommended", "full")][string]$Mode = "recommended")

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
try { $Host.UI.RawUI.WindowTitle = "texvim: installing TeX Live" } catch {}

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$log = Join-Path $env:LOCALAPPDATA "texvim-texlive.log"
Start-Transcript -Path $log -Force | Out-Null

function Say($msg) { Write-Host ""; Write-Host "== $msg" -ForegroundColor Cyan }
function Find-TeXLive {
  foreach ($root in @("$env:SystemDrive\texlive", "$env:USERPROFILE\texlive")) {
    $bin = Get-ChildItem "$root\*\bin\windows\latexmk.exe" -ErrorAction SilentlyContinue |
      Sort-Object FullName | Select-Object -Last 1
    if ($bin) { return $bin.DirectoryName }
  }
  return $null
}

try {
  Say "texvim: installing TeX Live ($Mode). Keep this window open; it closes by itself when done."
  if ($Mode -eq "full") { Write-Host "Everything in TeX Live: about 7 GB, usually 1-2 hours." }
  else { Write-Host "Recommended set: about 4 GB, usually 10-40 minutes." }

  # 1. A command-prompt AutoRun entry pointing to a missing file breaks every step of the
  #    installer. Remove it only if it is broken (the file it runs doesn't exist).
  foreach ($k in "HKCU:\Software\Microsoft\Command Processor", "HKLM:\Software\Microsoft\Command Processor") {
    $v = (Get-ItemProperty $k -Name AutoRun -ErrorAction SilentlyContinue).AutoRun
    if (-not $v) { continue }
    if ($v -match '^\s*"([^"]+)"') { $f = $Matches[1] } else { $f = ($v.Trim() -split '\s+')[0] }
    $f = [Environment]::ExpandEnvironmentVariables($f)
    if ($f -match '[\\:]' -and -not (Test-Path $f)) {
      try { Remove-ItemProperty $k -Name AutoRun -ErrorAction Stop; Write-Host "Removed a broken command-prompt AutoRun entry: $v" }
      catch { Write-Warning "A broken command-prompt AutoRun entry in $k may stop TeX Live installing: $v (run as administrator to remove it)" }
    }
  }

  # 2. Work in a folder without spaces, and point TEMP there too
  $work = Join-Path $env:SystemDrive "texvim-tl"
  if (-not (Test-Path $work)) { New-Item -ItemType Directory $work | Out-Null }
  $env:TEMP = $work; $env:TMP = $work

  # 3. Download TeX Live's installer (mirror.ctan.org picks a nearby mirror)
  Say "Downloading the TeX Live installer"
  $zip = Join-Path $work "install-tl.zip"
  $got = $false
  for ($i = 1; $i -le 3 -and -not $got; $i++) {
    try { Invoke-WebRequest -UseBasicParsing "https://mirror.ctan.org/systems/texlive/tlnet/install-tl.zip" -OutFile $zip; $got = $true }
    catch { Write-Warning "Download failed ($($_.Exception.Message)); retrying"; Start-Sleep 5 }
  }
  if (-not $got) { throw "Could not download TeX Live's installer. Check the internet connection and run setup again." }
  Get-ChildItem $work -Directory -Filter "install-tl-*" | Remove-Item -Recurse -Force
  # .NET directly: Expand-Archive in Windows PowerShell 5.1 fails on some PCs
  # ("Cannot find an overload for ExtractToDirectory")
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $work)
  $tl = Get-ChildItem $work -Directory -Filter "install-tl-*" | Sort-Object Name | Select-Object -Last 1
  if (-not $tl) { throw "TeX Live's installer archive was not as expected." }

  # 4. The profile says what to install, so the installer asks nothing
  # Install folder: C:\texlive\<year>, never under the user profile (which may contain a space)
  $year = "$((Get-Date).Year)"
  $rel = Join-Path $tl.FullName "release-texlive.txt"
  if (Test-Path $rel) { if ((Get-Content $rel -TotalCount 1) -match '(20\d\d)') { $year = $Matches[1] } }
  $root = "$($env:SystemDrive)/texlive"
  $tlprofile = Join-Path $work "texvim.profile"
  $lines = Get-Content (Join-Path $here "texlive.profile") | Where-Object { $_ -notmatch '^\s*#' -and $_.Trim() -ne "" }
  if ($Mode -eq "full") {
    $lines = @("selected_scheme scheme-full") + ($lines | Where-Object { $_ -notmatch '^(selected_scheme|collection-)' })
  }
  $lines += @("TEXDIR $root/$year", "TEXMFLOCAL $root/texmf-local", "TEXMFSYSCONFIG $root/$year/texmf-config",
    "TEXMFSYSVAR $root/$year/texmf-var", "TEXMFHOME ~/texmf", "TEXMFVAR ~/.texlive$year/texmf-var",
    "TEXMFCONFIG ~/.texlive$year/texmf-config")
  Set-Content -Path $tlprofile -Value $lines -Encoding ASCII

  # 5. Install. TeX Live's installer resumes an interrupted install when run again.
  Say "Installing TeX Live (lots of output below is normal)"
  $ok = $false
  for ($i = 1; $i -le 2 -and -not $ok; $i++) {
    Push-Location $tl.FullName
    & cmd.exe /d /c "install-tl-windows.bat -no-gui -profile $tlprofile"
    $code = $LASTEXITCODE
    Pop-Location
    if ($code -eq 0 -and (Find-TeXLive)) { $ok = $true } elseif ($i -lt 2) { Write-Warning "TeX Live's installer stopped (exit code $code); trying once more" }
  }
  $bin = Find-TeXLive
  if (-not $bin) { throw "TeX Live's installer did not finish (exit code $code)." }

  # 6. Fonts the templates use that are outside the recommended collections
  if ($Mode -eq "recommended") {
    Say "Adding the fonts the templates use"
    $extra = (Get-Content (Join-Path $here "texlive-extra.txt") -Raw).Split(" `r`n", [StringSplitOptions]::RemoveEmptyEntries)
    & "$bin\tlmgr.bat" install @extra
    if ($LASTEXITCODE -ne 0) { Write-Warning "Some extra fonts could not be installed; a few templates may not compile." }
  }

  # 7. Check it works
  & "$bin\latexmk.exe" -v | Select-Object -First 2
  if ($LASTEXITCODE -ne 0) { throw "latexmk does not run." }
  Say "TeX Live is installed in $(Split-Path (Split-Path $bin))"
  Remove-Item $zip -Force -ErrorAction SilentlyContinue
  Remove-Item $tl.FullName -Recurse -Force -ErrorAction SilentlyContinue
  Stop-Transcript | Out-Null
  Start-Sleep 3
  exit 0
}
catch {
  Write-Host ""
  Write-Host "TeX Live could not be installed: $($_.Exception.Message)" -ForegroundColor Red
  Write-Host "The full log is in $log"
  Stop-Transcript | Out-Null
  if ([Environment]::UserInteractive -and -not $env:CI) { Read-Host "Press Enter to close" | Out-Null }
  exit 1
}
