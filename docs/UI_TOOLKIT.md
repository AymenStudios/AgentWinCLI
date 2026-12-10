# AgentWinCLI Modern Win11 UI Toolkit (`ui`)

> **Developed by Aymen Abdelouahab — Atlasco Polytechnology**

AgentWinCLI ships with a native **Windows 11 Fluent Dark VCL UI Toolkit** compiled directly into the single executable (`awcli.exe` / `AgentWinCLI.exe`) with **zero external UI runtimes** (no Electron, no WebView2, no Python/Tkinter).

Every dialog applies:
- **DWM Dark Titlebar** (`DWMWA_USE_IMMERSIVE_DARK_MODE`) & **Windows 11 Rounded Corners** (`DWMWCP_ROUND`)
- **Dark Explorer Scrollbars & Inputs** (`SetWindowTheme(..., 'DarkMode_Explorer')`)
- **Custom Owner-Drawn Controls** (zebra-striped data grids, pill-hover lists, blue focus rings, `TModernButton` accents)
- **Full Keyboard Navigation** (`Enter` to confirm, `Esc` to cancel, `Up`/`Down` arrow routing from search boxes, `Ctrl+S` to save, `F5` to refresh)
- **Embedded Application Icon** (`MAINICON`) on every window and taskbar entry

---

## 1. Interactive Desktop Studio (`ui studio` / `ui launcher`)

Launch a full native desktop hub for running commands, browsing workspace files, viewing history, and opening quick tools:

```bat
awcli ui studio
awcli ui launcher --title="My Project Studio"
```

**Included in Desktop Studio:**
- **Workspace File Tree** (double-click to open/view files)
- **Interactive Command Bar** (`Enter` to execute any `awcli` command, pipeline, or external tool)
- **Monospace Output Console** with live result rendering
- **Command History** & **Quick Action Toolbar** (Dashboard, Command Palette, About)

---

## 2. Data & Media Viewers

### Filterable JSON Data Table (`ui table`)
Pipe any command's `--json` output directly into a live-searchable, zebra-striped table:

```bat
:: Live Windows processes
awcli -c "ps --json | ui table --title=\"Running Processes\""

:: FireDAC SQLite query results
awcli -c "db query \"SELECT * FROM users\" --sqlite=app.db --json | ui table --title=\"Users\""

:: Open a JSON file directly
awcli ui table report.json --title="Audit Report"
```

### CSV Data Grid (`ui grid`)
```bat
awcli ui grid data.csv --title="Sales Matrix"
```

### JSON Tree Inspector (`ui json`)
Expandable dark-mode `TTreeView` for nested JSON payloads:
```bat
awcli -c "sysinfo --json | ui json --title=\"Windows System Info\""
awcli ui json package.json
```

### Image Previewer (`ui preview`)
Displays PNG, JPG, BMP, or GIF files with resolution and file size metadata:
```bat
awcli ui preview assets\app_icon.png --title="App Icon Preview"
```

### Live Tailing Log Viewer (`ui log`)
Monitors a log file in real time with auto-scroll, Pause/Resume, and Clear controls:
```bat
awcli ui log logs\server.log --interval=500 --title="API Server Log"
```

### Code Viewer, Editor & Side-by-Side Diff (`ui view`, `ui edit`, `ui diff`)
```bat
awcli ui view src\Core\uScript.pas
awcli ui edit config.json --title="Edit Config"
awcli ui diff old_version.txt new_version.txt
```

---

## 3. Human-in-the-Loop Forms, Pickers & Command Palette

### Declarative Dynamic Form Builder (`ui form`)
Build multi-field forms on the fly and get structured JSON back (ideal for `.awsh` scripts and AI agents via MCP `ui_form`):

```bat
awcli ui form --title="Deploy Wizard" --fields="service:text:api,port:number:8080,env:choice:dev|staging|prod,tls:check:true,token:password:" --json
```

**Supported Field Types:**
| Type | Syntax | Control |
| :--- | :--- | :--- |
| `text` | `name:text:default` | Dark-themed single-line text box |
| `number` | `port:number:8080` | Numeric input |
| `password` | `secret:password:` | Masked password input (`*`) |
| `check` | `tls:check:true` | Boolean checkbox |
| `choice` | `env:choice:dev\|staging\|prod` | Dropdown selector |

### Searchable Single Picker (`ui pick`) & Multi-Select (`ui multi`)
```bat
awcli ui pick --title="Choose Target" --items="Win64,Win32,Linux,Docker"
awcli ui multi --title="Select Components" --items="Core,FireDAC,MCP,UI,Brain"
```

### VS Code-Style Command Palette (`ui palette`)
Fuzzy-searchable palette pre-loaded with all `awcli` commands (or custom items via `--items`):
```bat
awcli ui palette
awcli ui palette --items="Build Release,Run Tests,Open DB,Deploy"
```

### Native Dialogs (`ui msg`, `ui confirm`, `ui prompt`, `ui open`, `ui save`, `ui folder`, `ui color`, `ui font`)
```bat
awcli ui confirm "Deploy to production?" --title="Confirm Release"
awcli ui prompt "Enter release tag:" --default="v1.0.0"
awcli ui open --filter="Scripts (*.awsh)|*.awsh|All (*.*)|*.*" --multi
awcli ui save --default="export.json"
awcli ui folder --title="Select Output Folder"
awcli ui color --json
awcli ui font --json
```

---

## 4. Notifications, Cards, Tabs & Monitoring

### Advanced Animated Toasts (`ui toast`)
Non-blocking slide/fade desktop toast with severity accents and corner placement:
```bat
awcli ui toast "Build Succeeded" "Compiled Win64 Release in 3.2s" --type=success --position=bottom-right --duration=3000
awcli ui toast "Disk Warning" "Drive C: below 10% free" --type=warn --position=top-right --duration=4000
awcli ui toast "Error" "Database connection timed out" --type=error --position=bottom-left --duration=5000
```
- `--type`: `info` (default), `success`, `warn`, `error`
- `--position`: `bottom-right` (default), `top-right`, `bottom-left`, `top-left`
- `--duration`: display time in milliseconds (default `3000`)

### Modern Status Card (`ui card`) & Tabbed Viewer (`ui tabs`)
```bat
awcli ui card --title="Deployment Ready" --subtitle="Release v1.0.0" --badge="VERIFIED" --type=success --body="All checks passed."
awcli ui tabs --title="Build Summary" --tabs="Overview:Status OK|Metrics:0 Errors, 0 Warnings|Logs:See build.log"
```

### Progress Dialog (`ui progress`) & Live System Dashboard (`ui dashboard`)
```bat
awcli ui progress --title="Deploying" --text="Uploading artifacts..." --percent=75 --duration=2500
awcli ui progress --title="Indexing" --text="Scanning workspace..." --marquee --duration=2500
awcli ui dashboard --title="Live Windows Monitor"
awcli ui about
```

---

## 5. Desktop Automation & Window Management

```bat
:: Capture desktop screenshot to PNG
awcli ui screenshot --out=desktop.png

:: Inspect multi-monitor layout
awcli ui monitors --json

:: List visible windows (HWND, PID, class, title)
awcli ui windows --filter="Code" --json

:: Bring a window to the foreground
awcli ui focus "Visual Studio Code"

:: Move, resize, minimize, maximize, restore, or close a window
awcli ui window move "Notepad" --x=100 --y=100
awcli ui window resize "Notepad" --w=900 --h=600
awcli ui window maximize "Notepad"
```

---

## 6. Try the Included UI Demos

```bat
:: 15-in-1 interactive UI showcase (including Studio, Table, Preview, Palette, Cards, Tabs, Toasts)
awcli -f examples\ui_demo_showcase.awsh

:: Mini FireDAC SQLite GUI Explorer built in .awsh
awcli -f examples\ui_demo_db_explorer.awsh

:: Interactive GUI for AI Agent Brain DB (memories, tasks, context pack)
awcli -f examples\ui_demo_agent_hub.awsh
```
