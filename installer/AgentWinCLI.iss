; AgentWinCLI Inno Setup 6 Installer Script
; Developer: Aymen Abdelouahab (Atlasco Polytechnology)
; Features:
;   - Maximum LZMA2 Ultra64 solid compression + single-binary NTFS hardlink deduplication
;   - Global access: {app}\bin on PATH, Windows App Paths, C:\Windows\awcli.exe symlink, .awsh association
;   - Windows Terminal Profile Fragment with custom dark theme & icon
;   - Windows Explorer "Open AgentWinCLI Here" context menu
;   - Auto-detects AI Agents (Antigravity, Claude, Cursor, Windsurf, VS Code, Cline, Roo) & configures MCP
;   - Auto-detects VS Code, VS Code Insiders, Cursor, Windsurf & Notepad++ and installs .awsh extensions

#define AppName "AgentWinCLI"
#define AppShort "awcli"
#define AppVersion "1.0.0"
#define ExtVersion "1.2.0"
#define AppPublisher "Aymen Abdelouahab (Atlasco Polytechnology)"
#define AppExeName "AgentWinCLI.exe"

[Setup]
AppId={{8F3B1E4A-2C9D-4A7E-B612-9A0E5C4D21F8}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher={#AppPublisher}
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
AllowNoIcons=yes
OutputDir=..\dist
OutputBaseFilename=AgentWinCLI-Setup-{#AppVersion}-x64
; Maximum possible LZMA2 compression
Compression=lzma2/ultra64
SolidCompression=yes
InternalCompressLevel=ultra64
LZMAUseSeparateProcess=yes
LZMADictionarySize=65536
LZMANumFastBytes=273
LZMAAlgorithm=1
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=dialog
ChangesEnvironment=yes
ChangesAssociations=yes
WizardStyle=modern
SetupIconFile=..\assets\app_icon.ico
UninstallDisplayIcon={app}\assets\app_icon.ico

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "addtopath"; Description: "Add AgentWinCLI (awcli) to global System/User PATH"; GroupDescription: "Global CLI Access:"
Name: "winshim"; Description: "Install global awcli.exe link in C:\Windows (instant access everywhere without restart)"; GroupDescription: "Global CLI Access:"; Check: IsAdminInstallMode
Name: "explorerctx"; Description: "Add 'Open AgentWinCLI Here' to Windows Explorer right-click menu"; GroupDescription: "Global CLI Access:"
Name: "mcpauto"; Description: "Auto-configure MCP Server for detected AI Agents (Antigravity, Claude, Cursor, Windsurf, VS Code)"; GroupDescription: "AI Agent Integration:"; Check: IsAnyAiAgentInstalled
Name: "wtprofile"; Description: "Add 'AgentWinCLI (awcli)' profile to Windows Terminal"; GroupDescription: "Terminal & Editor Integration:"
Name: "vscodeext"; Description: "Install extended .awsh extension (IntelliSense, linter, runner) for VS Code / Cursor / Windsurf"; GroupDescription: "Terminal & Editor Integration:"; Check: IsAnyVSCodeForkInstalled
Name: "nppext"; Description: "Install .awsh syntax highlighting UDL for Notepad++"; GroupDescription: "Terminal & Editor Integration:"; Check: IsNotepadPPInstalled
Name: "assocawsh"; Description: "Associate .awsh script files with AgentWinCLI"; GroupDescription: "File Associations:"
Name: "startmenu"; Description: "Create Start Menu shortcuts (Shell, Desktop Studio, UI Showcase)"; GroupDescription: "Shortcuts:"

[Files]
; Pack AgentWinCLI.exe ONCE (awcli.exe is NTFS-hardlinked post-install to halve installer size!)
Source: "..\build\Win64\Release\AgentWinCLI.exe"; DestDir: "{app}\bin"; Flags: ignoreversion
Source: "..\assets\app_icon.ico"; DestDir: "{app}\assets"; Flags: ignoreversion
Source: "..\assets\script_icon.ico"; DestDir: "{app}\assets"; Flags: ignoreversion
Source: "..\assets\app_icon.png"; DestDir: "{app}\assets"; Flags: ignoreversion
Source: "..\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\docs\*"; DestDir: "{app}\docs"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\examples\*"; DestDir: "{app}\examples"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\extensions\*"; DestDir: "{app}\extensions"; Flags: ignoreversion recursesubdirs createallsubdirs

; Conditional auto-install directly into detected editors
Source: "..\extensions\vscode-awsh\*"; DestDir: "{%USERPROFILE}\.vscode\extensions\atlasco.awsh-lang-{#ExtVersion}"; Flags: ignoreversion recursesubdirs createallsubdirs; Tasks: vscodeext; Check: IsVSCodeInstalled
Source: "..\extensions\vscode-awsh\*"; DestDir: "{%USERPROFILE}\.vscode-insiders\extensions\atlasco.awsh-lang-{#ExtVersion}"; Flags: ignoreversion recursesubdirs createallsubdirs; Tasks: vscodeext; Check: IsVSCodeInsidersInstalled
Source: "..\extensions\vscode-awsh\*"; DestDir: "{%USERPROFILE}\.cursor\extensions\atlasco.awsh-lang-{#ExtVersion}"; Flags: ignoreversion recursesubdirs createallsubdirs; Tasks: vscodeext; Check: IsCursorInstalled
Source: "..\extensions\vscode-awsh\*"; DestDir: "{%USERPROFILE}\.windsurf\extensions\atlasco.awsh-lang-{#ExtVersion}"; Flags: ignoreversion recursesubdirs createallsubdirs; Tasks: vscodeext; Check: IsWindsurfInstalled
Source: "..\extensions\notepadpp\awsh-udl.xml"; DestDir: "{userappdata}\Notepad++\userDefineLangs"; Flags: ignoreversion; Tasks: nppext

[Icons]
Name: "{group}\AgentWinCLI Interactive Shell"; Filename: "{app}\bin\{#AppExeName}"; IconFilename: "{app}\assets\app_icon.ico"; WorkingDir: "{userdocs}"; Tasks: startmenu
Name: "{group}\AgentWinCLI Desktop Studio"; Filename: "{app}\bin\{#AppExeName}"; Parameters: "ui studio"; IconFilename: "{app}\assets\app_icon.ico"; WorkingDir: "{userdocs}"; Tasks: startmenu
Name: "{group}\AgentWinCLI UI Toolkit Showcase"; Filename: "{app}\bin\{#AppExeName}"; Parameters: "-f ""{app}\examples\ui_demo_showcase.awsh"""; IconFilename: "{app}\assets\script_icon.ico"; WorkingDir: "{app}"; Tasks: startmenu
Name: "{group}\Documentation (README)"; Filename: "{app}\README.md"; Tasks: startmenu
Name: "{group}\Uninstall AgentWinCLI"; Filename: "{uninstallexe}"; Tasks: startmenu

[Run]
Filename: "{app}\bin\{#AppExeName}"; Parameters: "ui studio"; Description: "Launch AgentWinCLI Desktop Studio"; Flags: postinstall nowait skipifsilent unchecked

[Registry]
; Windows App Paths (enables Win+R, ShellExecute, and "start awcli" globally)
Root: HKA; Subkey: "Software\Microsoft\Windows\CurrentVersion\App Paths\AgentWinCLI.exe"; ValueType: string; ValueName: ""; ValueData: "{app}\bin\AgentWinCLI.exe"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Microsoft\Windows\CurrentVersion\App Paths\AgentWinCLI.exe"; ValueType: string; ValueName: "Path"; ValueData: "{app}\bin"; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Microsoft\Windows\CurrentVersion\App Paths\awcli.exe"; ValueType: string; ValueName: ""; ValueData: "{app}\bin\awcli.exe"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Microsoft\Windows\CurrentVersion\App Paths\awcli.exe"; ValueType: string; ValueName: "Path"; ValueData: "{app}\bin"; Flags: uninsdeletevalue

; .awsh script file association
Root: HKA; Subkey: "Software\Classes\.awsh"; ValueType: string; ValueName: ""; ValueData: "AgentWinCLI.Script"; Flags: uninsdeletevalue; Tasks: assocawsh
Root: HKA; Subkey: "Software\Classes\AgentWinCLI.Script"; ValueType: string; ValueName: ""; ValueData: "AgentWinCLI Script"; Flags: uninsdeletekey; Tasks: assocawsh
Root: HKA; Subkey: "Software\Classes\AgentWinCLI.Script\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\assets\script_icon.ico,0"; Tasks: assocawsh
Root: HKA; Subkey: "Software\Classes\AgentWinCLI.Script\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\bin\{#AppExeName}"" -f ""%1"" %*"; Tasks: assocawsh
Root: HKA; Subkey: "Software\Classes\AgentWinCLI.Script\shell\edit_awcli"; ValueType: string; ValueName: ""; ValueData: "Edit in AgentWinCLI Editor"; Tasks: assocawsh
Root: HKA; Subkey: "Software\Classes\AgentWinCLI.Script\shell\edit_awcli"; ValueType: string; ValueName: "Icon"; ValueData: "{app}\assets\app_icon.ico"; Tasks: assocawsh
Root: HKA; Subkey: "Software\Classes\AgentWinCLI.Script\shell\edit_awcli\command"; ValueType: string; ValueName: ""; ValueData: """{app}\bin\{#AppExeName}"" ui edit ""%1"""; Tasks: assocawsh

; Windows Explorer right-click "Open AgentWinCLI Here" (folder & background)
Root: HKA; Subkey: "Software\Classes\Directory\shell\AgentWinCLI"; ValueType: string; ValueName: ""; ValueData: "Open AgentWinCLI Here"; Flags: uninsdeletekey; Tasks: explorerctx
Root: HKA; Subkey: "Software\Classes\Directory\shell\AgentWinCLI"; ValueType: string; ValueName: "Icon"; ValueData: "{app}\assets\app_icon.ico"; Tasks: explorerctx
Root: HKA; Subkey: "Software\Classes\Directory\shell\AgentWinCLI\command"; ValueType: string; ValueName: ""; ValueData: """{app}\bin\{#AppExeName}"""; Tasks: explorerctx
Root: HKA; Subkey: "Software\Classes\Directory\Background\shell\AgentWinCLI"; ValueType: string; ValueName: ""; ValueData: "Open AgentWinCLI Here"; Flags: uninsdeletekey; Tasks: explorerctx
Root: HKA; Subkey: "Software\Classes\Directory\Background\shell\AgentWinCLI"; ValueType: string; ValueName: "Icon"; ValueData: "{app}\assets\app_icon.ico"; Tasks: explorerctx
Root: HKA; Subkey: "Software\Classes\Directory\Background\shell\AgentWinCLI\command"; ValueType: string; ValueName: ""; ValueData: """{app}\bin\{#AppExeName}"""; Tasks: explorerctx

[Code]
const
  EnvKeyAdmin = 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment';
  EnvKeyUser  = 'Environment';

function CreateSymbolicLinkW(lpSymlinkFileName, lpTargetFileName: string; dwFlags: DWORD): Boolean;
  external 'CreateSymbolicLinkW@kernel32.dll stdcall';

function CreateHardLinkW(lpFileName, lpExistingFileName: string; lpSecurityAttributes: LongInt): Boolean;
  external 'CreateHardLinkW@kernel32.dll stdcall';

function IsVSCodeInstalled: Boolean;
begin
  Result :=
    DirExists(ExpandConstant('{%USERPROFILE}\.vscode')) or
    FileExists(ExpandConstant('{localappdata}\Programs\Microsoft VS Code\Code.exe')) or
    FileExists(ExpandConstant('{autopf}\Microsoft VS Code\Code.exe'));
end;

function IsVSCodeInsidersInstalled: Boolean;
begin
  Result :=
    DirExists(ExpandConstant('{%USERPROFILE}\.vscode-insiders')) or
    FileExists(ExpandConstant('{localappdata}\Programs\Microsoft VS Code Insiders\Code - Insiders.exe'));
end;

function IsCursorInstalled: Boolean;
begin
  Result :=
    DirExists(ExpandConstant('{%USERPROFILE}\.cursor')) or
    FileExists(ExpandConstant('{localappdata}\Programs\cursor\Cursor.exe'));
end;

function IsWindsurfInstalled: Boolean;
begin
  Result :=
    DirExists(ExpandConstant('{%USERPROFILE}\.windsurf')) or
    DirExists(ExpandConstant('{%USERPROFILE}\.codeium\windsurf'));
end;

function IsAnyVSCodeForkInstalled: Boolean;
begin
  Result := IsVSCodeInstalled or IsVSCodeInsidersInstalled or IsCursorInstalled or IsWindsurfInstalled;
end;

function IsAnyAiAgentInstalled: Boolean;
begin
  Result :=
    DirExists(ExpandConstant('{%USERPROFILE}\.gemini\antigravity')) or
    DirExists(ExpandConstant('{userappdata}\Claude')) or
    DirExists(ExpandConstant('{%USERPROFILE}\.claude')) or
    FileExists(ExpandConstant('{%USERPROFILE}\.claude.json')) or
    IsCursorInstalled or
    IsWindsurfInstalled or
    DirExists(ExpandConstant('{userappdata}\Code\User'));
end;

function IsNotepadPPInstalled: Boolean;
begin
  Result :=
    DirExists(ExpandConstant('{userappdata}\Notepad++')) or
    FileExists(ExpandConstant('{autopf}\Notepad++\notepad++.exe')) or
    FileExists(ExpandConstant('{commonpf32}\Notepad++\notepad++.exe'));
end;

function GetEnvRootKey: Integer;
begin
  if IsAdminInstallMode then
    Result := HKEY_LOCAL_MACHINE
  else
    Result := HKEY_CURRENT_USER;
end;

function GetEnvSubKey: string;
begin
  if IsAdminInstallMode then
    Result := EnvKeyAdmin
  else
    Result := EnvKeyUser;
end;

function PathContainsDir(const PathStr, Dir: string): Boolean;
begin
  Result := Pos(';' + UpperCase(Dir) + ';', ';' + UpperCase(PathStr) + ';') > 0;
end;

procedure AddDirToPath(const Dir: string);
var
  Paths: string;
begin
  if not RegQueryStringValue(GetEnvRootKey, GetEnvSubKey, 'Path', Paths) then
    Paths := '';
  if PathContainsDir(Paths, Dir) then Exit;
  if (Paths <> '') and (Paths[Length(Paths)] <> ';') then
    Paths := Paths + ';';
  Paths := Paths + Dir;
  RegWriteExpandStringValue(GetEnvRootKey, GetEnvSubKey, 'Path', Paths);
end;

procedure RemoveDirFromPath(const Dir: string);
var
  Paths, UpperPaths, UpperDir: string;
  P: Integer;
begin
  if not RegQueryStringValue(GetEnvRootKey, GetEnvSubKey, 'Path', Paths) then Exit;
  UpperPaths := ';' + UpperCase(Paths) + ';';
  UpperDir := ';' + UpperCase(Dir) + ';';
  P := Pos(UpperDir, UpperPaths);
  if P = 0 then Exit;
  Delete(Paths, P, Length(Dir));
  StringChangeEx(Paths, ';;', ';', True);
  if (Length(Paths) > 0) and (Paths[1] = ';') then Delete(Paths, 1, 1);
  if (Length(Paths) > 0) and (Paths[Length(Paths)] = ';') then Delete(Paths, Length(Paths), 1);
  RegWriteExpandStringValue(GetEnvRootKey, GetEnvSubKey, 'Path', Paths);
end;

procedure CreateBinAlias;
var
  TargetExe, AliasExe: string;
begin
  TargetExe := ExpandConstant('{app}\bin\AgentWinCLI.exe');
  AliasExe  := ExpandConstant('{app}\bin\awcli.exe');
  if FileExists(AliasExe) then DeleteFile(AliasExe);
  // NTFS hardlink uses 0 extra disk bytes; fallback to FileCopy if cross-FS
  if not CreateHardLinkW(AliasExe, TargetExe, 0) then
    FileCopy(TargetExe, AliasExe, False);
end;

procedure InstallWindowsLinks;
var
  TargetExe, LinkAwcli, LinkFull: string;
begin
  TargetExe := ExpandConstant('{app}\bin\AgentWinCLI.exe');
  LinkAwcli := ExpandConstant('{win}\awcli.exe');
  LinkFull  := ExpandConstant('{win}\AgentWinCLI.exe');
  if FileExists(LinkAwcli) then DeleteFile(LinkAwcli);
  if FileExists(LinkFull) then DeleteFile(LinkFull);
  if not CreateSymbolicLinkW(LinkAwcli, TargetExe, 0) then
    FileCopy(TargetExe, LinkAwcli, False);
  if not CreateSymbolicLinkW(LinkFull, TargetExe, 0) then
    FileCopy(TargetExe, LinkFull, False);
end;

procedure RemoveWindowsLinks;
var
  AliasExe, LinkAwcli, LinkFull: string;
begin
  AliasExe  := ExpandConstant('{app}\bin\awcli.exe');
  LinkAwcli := ExpandConstant('{win}\awcli.exe');
  LinkFull  := ExpandConstant('{win}\AgentWinCLI.exe');
  if FileExists(AliasExe) then DeleteFile(AliasExe);
  if FileExists(LinkAwcli) then DeleteFile(LinkAwcli);
  if FileExists(LinkFull) then DeleteFile(LinkFull);
end;

procedure InstallWindowsTerminalProfile;
var
  FragDir, FragPath, ExePath, EscExe, IconPath, EscIcon, JsonText: string;
begin
  if IsAdminInstallMode then
    FragDir := ExpandConstant('{commonappdata}\Microsoft\Windows Terminal\Fragments\AgentWinCLI')
  else
    FragDir := ExpandConstant('{localappdata}\Microsoft\Windows Terminal\Fragments\AgentWinCLI');
  ForceDirectories(FragDir);
  FragPath := FragDir + '\agentwincli.json';
  ExePath := ExpandConstant('{app}\bin\AgentWinCLI.exe');
  EscExe := ExePath;
  StringChangeEx(EscExe, '\', '\\', True);
  IconPath := ExpandConstant('{app}\assets\app_icon.png');
  EscIcon := IconPath;
  StringChangeEx(EscIcon, '\', '\\', True);

  JsonText :=
    '{' + #13#10 +
    '  "profiles": [' + #13#10 +
    '    {' + #13#10 +
    '      "name": "AgentWinCLI (awcli)",' + #13#10 +
    '      "commandline": "\"' + EscExe + '\"", ' + #13#10 +
    '      "icon": "' + EscIcon + '",' + #13#10 +
    '      "startingDirectory": "%USERPROFILE%",' + #13#10 +
    '      "colorScheme": "AgentWinCLI Dark",' + #13#10 +
    '      "tabTitle": "AgentWinCLI"' + #13#10 +
    '    }' + #13#10 +
    '  ],' + #13#10 +
    '  "schemes": [' + #13#10 +
    '    {' + #13#10 +
    '      "name": "AgentWinCLI Dark",' + #13#10 +
    '      "background": "#12161F",' + #13#10 +
    '      "foreground": "#E2E8F0",' + #13#10 +
    '      "cursorColor": "#61DAFB",' + #13#10 +
    '      "selectionBackground": "#2B3B55",' + #13#10 +
    '      "black": "#1E2430", "red": "#F87171", "green": "#4ADE80", "yellow": "#FACC15",' + #13#10 +
    '      "blue": "#60A5FA", "purple": "#C084FC", "cyan": "#22D3EE", "white": "#E2E8F0",' + #13#10 +
    '      "brightBlack": "#64748B", "brightRed": "#FCA5A5", "brightGreen": "#86EFAC", "brightYellow": "#FDE047",' + #13#10 +
    '      "brightBlue": "#93C5FD", "brightPurple": "#D8B4FE", "brightCyan": "#67E8F9", "brightWhite": "#F8FAFC"' + #13#10 +
    '    }' + #13#10 +
    '  ]' + #13#10 +
    '}' + #13#10;
  SaveStringToFile(FragPath, JsonText, False);
end;

procedure RemoveWindowsTerminalProfile;
var
  FragPath: string;
begin
  if IsAdminInstallMode then
    FragPath := ExpandConstant('{commonappdata}\Microsoft\Windows Terminal\Fragments\AgentWinCLI\agentwincli.json')
  else
    FragPath := ExpandConstant('{localappdata}\Microsoft\Windows Terminal\Fragments\AgentWinCLI\agentwincli.json');
  if FileExists(FragPath) then DeleteFile(FragPath);
end;

procedure RunMcpAutoInstall;
var
  ExePath, AliasPath: string;
  ResultCode: Integer;
begin
  ExePath := ExpandConstant('{app}\bin\AgentWinCLI.exe');
  AliasPath := ExpandConstant('{app}\bin\awcli.exe');
  if FileExists(ExePath) then
    Exec(ExePath, 'mcp install --exe="' + AliasPath + '"', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
end;

procedure RunMcpAutoUninstall;
var
  ExePath: string;
  ResultCode: Integer;
begin
  ExePath := ExpandConstant('{app}\bin\AgentWinCLI.exe');
  if FileExists(ExePath) then
    Exec(ExePath, 'mcp uninstall', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
  begin
    CreateBinAlias;
    if WizardIsTaskSelected('addtopath') then
      AddDirToPath(ExpandConstant('{app}\bin'));
    if IsAdminInstallMode and WizardIsTaskSelected('winshim') then
      InstallWindowsLinks;
    if WizardIsTaskSelected('wtprofile') then
      InstallWindowsTerminalProfile;
    if WizardIsTaskSelected('mcpauto') then
      RunMcpAutoInstall;
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then
  begin
    // Run before AgentWinCLI.exe is deleted so AI agent MCP configs are cleanly scrubbed
    RunMcpAutoUninstall;
  end
  else if CurUninstallStep = usPostUninstall then
  begin
    RemoveDirFromPath(ExpandConstant('{app}\bin'));
    RemoveWindowsLinks;
    RemoveWindowsTerminalProfile;
  end;
end;
