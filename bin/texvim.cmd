@echo off
rem texvim launcher (Windows): Neovim with this config, wherever this folder is.
rem Run it from anywhere, or add this bin folder to your PATH to type just: texvim
setlocal
for %%I in ("%~dp0..") do set "TEXVIM_DIR=%%~fI"
for %%I in ("%TEXVIM_DIR%") do set "NVIM_APPNAME=%%~nxI"
for %%I in ("%TEXVIM_DIR%\..") do set "TEXVIM_PARENT=%%~fI"
rem Neovim finds a config as <config dir>\<NVIM_APPNAME>: point it here if it is somewhere else
if /I not "%TEXVIM_PARENT%"=="%LOCALAPPDATA%" set "XDG_CONFIG_HOME=%TEXVIM_PARENT%"
where nvim >nul 2>nul || (echo texvim needs Neovim 0.11 or newer: winget install Neovim.Neovim & exit /b 1)
nvim %*
