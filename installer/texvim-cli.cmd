@echo off
rem texvim in the terminal you are in (installed as <install folder>\bin\texvim.cmd).
rem Uses the Neovim and the config installed with texvim; your own Neovim is not touched.
setlocal
for %%I in ("%~dp0..") do set "TEXVIM_HOME=%%~fI"
set "NVIM_APPNAME=texvim"
set "XDG_CONFIG_HOME=%TEXVIM_HOME%\config"
set "PATH=%TEXVIM_HOME%\nvim\bin;%TEXVIM_HOME%\git\cmd;%TEXVIM_HOME%\tools;%TEXVIM_HOME%\chafa;%PATH%"
"%TEXVIM_HOME%\nvim\bin\nvim.exe" %*
