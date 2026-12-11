; texvim for Windows: one installer with everything (Inno Setup 6). Built by
; .github/workflows/windows.yml: fetch.ps1 puts Neovim, WezTerm, MinGit, chafa and the config
; in build\, then:  iscc /DAppVersion=1.2.3 /DNumVersion=1.2.3.0 texvim.iss
;
; Installs per user (no administrator needed) into %LOCALAPPDATA%\Programs\texvim:
;   nvim\     Neovim (bundled: a Neovim you installed yourself is not touched)
;   wezterm\  the terminal that makes the texvim window (texvim.lua is its setup)
;   git\      MinGit, which downloads the editor's plugins on first start
;   chafa\    draws template previews in the picker
;   tools\    ripgrep and fd: file search and grep
;   version.txt  the installed version (texvim's update check reads it)
;   config\texvim\  the texvim config (this repository)
;   bin\texvim.cmd  texvim in any terminal
; TeX is not bundled (several GB): setup finds an installed TeX Live / MiKTeX, or installs TeX Live.

#ifndef AppVersion
  #define AppVersion "0.0.0-dev"
#endif
#ifndef NumVersion
  #define NumVersion "0.0.0.0"
#endif

[Setup]
AppId={{6B0C2E7E-8A41-4C5E-9F1D-3B7E2D9A4C11}
AppName=texvim
AppVersion={#AppVersion}
AppVerName=texvim {#AppVersion}
VersionInfoVersion={#NumVersion}
AppPublisher=texvim
AppComments=An Overleaf-style LaTeX editor built on Neovim
DefaultDirName={localappdata}\Programs\texvim
DisableProgramGroupPage=yes
DisableDirPage=auto
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
OutputDir=Output
OutputBaseFilename=texvim-setup
SetupIconFile=texvim.ico
UninstallDisplayIcon={app}\texvim.ico
UninstallDisplayName=texvim
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ChangesEnvironment=yes
ChangesAssociations=yes
CloseApplications=yes
RestartApplications=no

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked
Name: "assoc"; Description: "Open .tex files with texvim (double-click in Explorer)"
Name: "path"; Description: "Add the ""texvim"" command for PowerShell and other terminals"; Flags: unchecked

[InstallDelete]
; a clean copy on every install/update (your settings and plugins live elsewhere and are kept)
Type: filesandordirs; Name: "{app}\config"
Type: filesandordirs; Name: "{app}\nvim"
Type: filesandordirs; Name: "{app}\wezterm"
Type: filesandordirs; Name: "{app}\git"
Type: filesandordirs; Name: "{app}\chafa"
Type: filesandordirs; Name: "{app}\tools"

[Files]
Source: "build\nvim\*"; DestDir: "{app}\nvim"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "build\wezterm\*"; DestDir: "{app}\wezterm"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "build\git\*"; DestDir: "{app}\git"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "build\chafa\*"; DestDir: "{app}\chafa"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "build\tools\*"; DestDir: "{app}\tools"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "build\config\*"; DestDir: "{app}\config\texvim"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "build\versions.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "texvim.lua"; DestDir: "{app}"; Flags: ignoreversion
Source: "texvim.ico"; DestDir: "{app}"; Flags: ignoreversion
Source: "texvim-cli.cmd"; DestDir: "{app}\bin"; DestName: "texvim.cmd"; Flags: ignoreversion
Source: "install-texlive.ps1"; DestDir: "{app}\tex"; Flags: ignoreversion
Source: "texlive.profile"; DestDir: "{app}\tex"; Flags: ignoreversion
Source: "texlive-extra.txt"; DestDir: "{app}\tex"; Flags: ignoreversion

[Icons]
Name: "{userprograms}\texvim"; Filename: "{app}\wezterm\wezterm-gui.exe"; Parameters: "--config-file ""{app}\texvim.lua"" start --always-new-process"; WorkingDir: "{userdocs}"; IconFilename: "{app}\texvim.ico"; Comment: "LaTeX editor"
Name: "{userdesktop}\texvim"; Filename: "{app}\wezterm\wezterm-gui.exe"; Parameters: "--config-file ""{app}\texvim.lua"" start --always-new-process"; WorkingDir: "{userdocs}"; IconFilename: "{app}\texvim.ico"; Comment: "LaTeX editor"; Tasks: desktopicon

[Registry]
; .tex files: "Open with texvim", and the default if no other program has claimed .tex
Root: HKCU; Subkey: "Software\Classes\texvim.tex"; ValueType: string; ValueName: ""; ValueData: "LaTeX document"; Flags: uninsdeletekey; Tasks: assoc
Root: HKCU; Subkey: "Software\Classes\texvim.tex\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\texvim.ico"; Tasks: assoc
Root: HKCU; Subkey: "Software\Classes\texvim.tex\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\wezterm\wezterm-gui.exe"" --config-file ""{app}\texvim.lua"" start --always-new-process -- ""{app}\nvim\bin\nvim.exe"" ""%1"""; Tasks: assoc
Root: HKCU; Subkey: "Software\Classes\.tex\OpenWithProgids"; ValueType: string; ValueName: "texvim.tex"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assoc
Root: HKCU; Subkey: "Software\Classes\.tex"; ValueType: string; ValueName: ""; ValueData: "texvim.tex"; Flags: createvalueifdoesntexist uninsdeletevalue; Tasks: assoc
Root: HKCU; Subkey: "Software\Classes\Applications\wezterm-gui.exe"; ValueType: string; ValueName: "FriendlyAppName"; ValueData: "texvim"; Flags: uninsdeletekey; Tasks: assoc

[Run]
Filename: "{app}\wezterm\wezterm-gui.exe"; Parameters: "--config-file ""{app}\texvim.lua"" start --always-new-process"; WorkingDir: "{userdocs}"; Description: "Start texvim"; Flags: nowait postinstall skipifsilent
; :TexUpdate runs setup with /SILENT /RELAUNCH=1: open texvim again when the update is done
Filename: "{app}\wezterm\wezterm-gui.exe"; Parameters: "--config-file ""{app}\texvim.lua"" start --always-new-process"; WorkingDir: "{userdocs}"; Flags: nowait; Check: Relaunch

[UninstallDelete]
; the downloaded plugins and language servers (several hundred MB); your settings, highlights
; and spelling words in %LOCALAPPDATA%\texvim-data are kept
Type: filesandordirs; Name: "{localappdata}\texvim-data\lazy"
Type: filesandordirs; Name: "{localappdata}\texvim-data\mason"

[Code]
var
  TexPage: TInputOptionWizardPage;
  TexFoundAt: String;

{ ---- Finding an installed TeX ------------------------------------------------------------ }

function SearchPathList(const Name, PathList: String): String;
begin
  Result := '';
  if PathList <> '' then Result := FileSearch(Name, PathList);
end;

function FindTeX(): String;
var
  FindRec: TFindRec;
  P, UserPath, SysPath: String;
begin
  { PATH of this process, then the saved PATHs (this process may predate a fresh TeX install) }
  Result := SearchPathList('latexmk.exe', GetEnv('PATH'));
  if Result <> '' then Exit;
  if RegQueryStringValue(HKCU, 'Environment', 'Path', UserPath) then
    Result := SearchPathList('latexmk.exe', UserPath);
  if Result <> '' then Exit;
  if RegQueryStringValue(HKLM, 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment', 'Path', SysPath) then
    Result := SearchPathList('latexmk.exe', SysPath);
  if Result <> '' then Exit;
  { TeX Live in its usual places }
  if FindFirst(ExpandConstant('{sd}\texlive\*'), FindRec) then
  try
    repeat
      P := ExpandConstant('{sd}\texlive\') + FindRec.Name + '\bin\windows\latexmk.exe';
      if FileExists(P) then Result := P;
    until not FindNext(FindRec);
  finally
    FindClose(FindRec);
  end;
  if Result <> '' then Exit;
  { MiKTeX (per user or for all users) }
  P := ExpandConstant('{localappdata}\Programs\MiKTeX\miktex\bin\x64\pdflatex.exe');
  if FileExists(P) then begin Result := P; Exit; end;
  P := ExpandConstant('{commonpf64}\MiKTeX\miktex\bin\x64\pdflatex.exe');
  if FileExists(P) then begin Result := P; Exit; end;
end;

{ ---- The LaTeX page ---------------------------------------------------------------------- }

procedure InitializeWizard();
begin
  TexFoundAt := FindTeX();
  TexPage := CreateInputOptionPage(wpSelectTasks,
    'LaTeX', 'texvim compiles your documents with a TeX distribution.',
    'No TeX distribution (TeX Live or MiKTeX) was found on this PC. Setup can install TeX Live for you: ' +
    'it is downloaded while setup runs, so stay online. Progress is shown in a separate window.',
    True, False);
  TexPage.Add('TeX Live, recommended set: everything the templates use plus the common packages (about 4 GB, 10-40 minutes)');
  TexPage.Add('TeX Live, everything (about 7 GB, 1-2 hours)');
  TexPage.Add('Nothing for now: I will install TeX Live or MiKTeX myself (run this setup again to install it later)');
  TexPage.SelectedValueIndex := 0;
end;

{ /RELAUNCH=1: started by :TexUpdate, so start texvim again at the end }
function Relaunch(): Boolean;
begin
  Result := ExpandConstant('{param:RELAUNCH|0}') = '1';
end;

{ /TEX=recommended|full|skip on the command line (used for silent installs) }
function TexParam(): String;
begin
  Result := Lowercase(ExpandConstant('{param:TEX|}'));
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := (PageID = TexPage.ID) and ((TexFoundAt <> '') or (TexParam() <> ''));
end;

function TexChoice(): String;
begin
  Result := TexParam();
  if Result <> '' then Exit;
  if (TexFoundAt <> '') or WizardSilent() then begin Result := 'skip'; Exit; end;
  case TexPage.SelectedValueIndex of
    0: Result := 'recommended';
    1: Result := 'full';
  else
    Result := 'skip';
  end;
end;

function UpdateReadyMemo(Space, NewLine, MemoUserInfoInfo, MemoDirInfo, MemoTypeInfo,
  MemoComponentsInfo, MemoGroupInfo, MemoTasksInfo: String): String;
var
  Tex: String;
begin
  if TexFoundAt <> '' then Tex := 'already installed (' + TexFoundAt + ')'
  else if TexChoice() = 'recommended' then Tex := 'install TeX Live, recommended set'
  else if TexChoice() = 'full' then Tex := 'install all of TeX Live'
  else Tex := 'not installed now';
  Result := MemoDirInfo + NewLine + NewLine;
  if MemoTasksInfo <> '' then Result := Result + MemoTasksInfo + NewLine + NewLine;
  Result := Result + 'LaTeX:' + NewLine + Space + Tex;
end;

{ ---- PATH (the "texvim" command) ------------------------------------------------------- }

function PathHas(const Paths, Dir: String): Boolean;
begin
  Result := Pos(';' + Lowercase(Dir) + ';', ';' + Lowercase(Paths) + ';') > 0;
end;

procedure AddToUserPath(const Dir: String);
var
  Paths: String;
begin
  if not RegQueryStringValue(HKCU, 'Environment', 'Path', Paths) then Paths := '';
  if PathHas(Paths, Dir) then Exit;
  if (Paths <> '') and (Copy(Paths, Length(Paths), 1) <> ';') then Paths := Paths + ';';
  RegWriteExpandStringValue(HKCU, 'Environment', 'Path', Paths + Dir);
end;

procedure RemoveFromUserPath(const Dir: String);
var
  Paths: String;
  P: Integer;
begin
  if not RegQueryStringValue(HKCU, 'Environment', 'Path', Paths) then Exit;
  Paths := ';' + Paths + ';';
  P := Pos(';' + Lowercase(Dir) + ';', Lowercase(Paths));
  if P = 0 then Exit;
  Delete(Paths, P, Length(Dir) + 1);
  Paths := Copy(Paths, 2, Length(Paths) - 2);
  RegWriteExpandStringValue(HKCU, 'Environment', 'Path', Paths);
end;

{ ---- After the files are in place: PATH, then TeX Live --------------------------------- }

procedure CurStepChanged(CurStep: TSetupStep);
var
  Mode, Script: String;
  Code: Integer;
begin
  if CurStep <> ssPostInstall then Exit;
  SaveStringToFile(ExpandConstant('{app}\version.txt'), '{#AppVersion}', False);
  if WizardIsTaskSelected('path') then AddToUserPath(ExpandConstant('{app}\bin'));
  Mode := TexChoice();
  if (Mode <> 'recommended') and (Mode <> 'full') then Exit;
  WizardForm.StatusLabel.Caption := 'Installing TeX Live: progress is shown in the other window. This takes a while...';
  WizardForm.ProgressGauge.Style := npbstMarquee;
  Script := ExpandConstant('{app}\tex\install-texlive.ps1');
  if not Exec('powershell.exe', '-NoProfile -ExecutionPolicy Bypass -File "' + Script + '" -Mode ' + Mode,
    '', SW_SHOW, ewWaitUntilTerminated, Code) or (Code <> 0) then
    SuppressibleMsgBox('TeX Live could not be installed. The log is in ' +
      ExpandConstant('{localappdata}\texvim-texlive.log') + '.' + #13#10#13#10 +
      'texvim itself is installed. Run this setup again to retry, or install TeX Live or MiKTeX yourself.',
      mbError, MB_OK, IDOK);
  WizardForm.ProgressGauge.Style := npbstNormal;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then RemoveFromUserPath(ExpandConstant('{app}\bin'));
end;
