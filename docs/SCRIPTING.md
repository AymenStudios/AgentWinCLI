# AgentWinCLI Scripting Language (`.awsh`) Reference

> **Developed by Aymen Abdelouahab — Atlasco Polytechnology**

AgentWinCLI includes a built-in, zero-dependency scripting language designed to replace PowerShell, CMD batch files, and Bash scripts on Windows for both humans and AI agents.

---

## 1. Execution Modes

```bat
:: Run a script file with positional arguments ($1, $2, ...)
awcli -f deploy.awsh production Win64

:: Double-click any .awsh file (when installed via Inno Setup)
:: or run inside the interactive shell:
run deploy.awsh production Win64

:: Inline script execution (\n separates statements)
awcli -e "let x = 7\nlet y = $x * 6\necho Answer is $y"

:: Evaluate a single expression
awcli eval "upper('atlasco') + ' ' + str(10 + 2)"

:: Interactive REPL multi-line blocks (auto-prompts "... > " until matching "end")
awcli
```

---

## 2. Comments, Quoting & Variables

```awsh
# Comments start with #
let name = "AgentWinCLI"
let count = 10
let total = ($count + 5) * 2
set greeting = "Hello, $name! Total = ${total}"

# Windows paths work safely inside double quotes (backslashes are NOT mangled)
let cfg = "C:\newfolder\target\config.json"

inc count        # count = 11
inc count 5      # count = 16
dec count 2      # count = 14
unset greeting   # remove variable
```

### Special Variables
| Variable | Meaning |
| :--- | :--- |
| `$?` | Exit code of the last executed command (`0` = success) |
| `$CWD` | Current working directory |
| `$0` | Current script file path |
| `$1`..`$9` | Positional script or function arguments |
| `$#` | Number of positional arguments |
| `$ENV_VAR` | Falls back to Windows environment variables if no script variable matches |

---

## 3. Command Substitution & Piping

Capture the stdout of any built-in command or external Windows executable directly into an expression, or pipe structured JSON directly into GUI/data tools:

```awsh
let branch = $(git rev-parse --abbrev-ref HEAD)
let files = $(find *.ts src)
echo "On branch $branch with $(count_lines($files)) TypeScript files"

# Pipe structured JSON directly into the Modern Win11 filterable table
ps --json | ui table --title="Running Processes"
```

---

## 4. Operators & Precedence (Highest to Lowest)

1. Parentheses `( ... )`, function calls `fn(...)`, command substitution `$(...)`
2. Unary `!` (logical NOT), `-` (numeric negation)
3. Multiplicative `*`, `/`, `%`
4. Additive `+` (numeric add if both operands are numbers, string concatenation otherwise), `-`
5. Comparison `==`, `!=`, `<`, `<=`, `>`, `>=`, `~=` (regex match)
6. Logical AND `&&`
7. Logical OR `||`

---

## 5. Control Flow

### `if` / `elif` / `else` / `end`
```awsh
if exists("package.json") && $count > 5
  echo "Ready to build"
elif $count == 0
  echo "Nothing to do"
else
  echo "Fallback"
end
```

### `match` / `case` / `default` / `end`
```awsh
match $env
  case "prod"
    echo "Deploying to PRODUCTION"
  case "staging"
    echo "Deploying to STAGING"
  default
    echo "Local dev mode"
end
```

### `for` Loops
```awsh
# Numeric range (ascending or descending)
for i in 1..5
  echo "Step $i"
end

# Comma-separated list
for target in Win64,Win32
  echo "Building $target"
end

# Multiline command output
for file in $(find *.py src)
  echo "Found: $file"
end
```

### `while` Loops, `break`, and `continue`
```awsh
let n = 0
while $n < 10
  inc n
  if $n == 3
    continue
  end
  if $n == 6
    break
  end
  echo "n=$n"
end
```
*(Safety guard: `while` loops stop at 100,000 iterations to prevent runaway agent loops.)*

---

## 6. Functions & `import`

```awsh
# Load shared helpers from another .awsh file
import "examples\helpers.awsh"

fn greet(who, role)
  echo "Hello $who ($role)"
  return upper($who)
end

# Call as a command
greet "Aymen" "Architect"

# Or call inside an expression
let tag = greet("Aymen", "Lead")
```

---

## 7. Error Handling & Assertions

```awsh
try
  db query "SELECT * FROM missing" --sqlite=app.db
catch err
  echo "Recovered from error: $err"
end

# Assertions (fail with exit code 1 when false)
assert exists("README.md") -- README.md must exist!
assert $total == 30 -- Expected total to be 30
```

---

## 8. Built-in Expression Functions (30+)

| Function | Description |
| :--- | :--- |
| `len(s)` | String length |
| `upper(s)` / `lower(s)` / `trim(s)` | Case & whitespace transforms |
| `replace(s, old, new)` | Replace all occurrences |
| `contains(s, sub)` | Returns `true` if `sub` is in `s` |
| `startswith(s, prefix)` / `endswith(s, suffix)` | Prefix/suffix check |
| `substr(s, start, count)` | 1-based substring |
| `regex_match(s, pattern)` | Returns `true` if regex matches |
| `regex_replace(s, pattern, repl)` | Regex replacement |
| `count_lines(s)` | Count lines in multiline string |
| `exists(path)` / `isfile(path)` / `isdir(path)` | Filesystem checks |
| `read(path)` | Read UTF-8 file contents |
| `path_join(a, b)` / `basename(p)` / `dirname(p)` / `ext(p)` | Path utilities |
| `env(name)` | Read Windows environment variable |
| `json_get(jsonStr, path)` | Query JSON string (e.g. `data.items[0].name`) |
| `int(x)` / `str(x)` / `min(a, b)` / `max(a, b)` / `abs(n)` | Conversion & math |
| `now()` / `date()` / `uuid()` | ISO-8601 timestamp, `yyyy-mm-dd`, RFC-4122 UUID |

---

## 9. Editor Syntax Highlighting & Snippets

AgentWinCLI ships with first-class `.awsh` language support (automatically installed by Inno Setup if detected):
- **VS Code / Cursor / Windsurf**: `extensions\vscode-awsh\` (`v1.2.0`) — Full **Run & Debug** (`F5` interactive debugger with gutter breakpoints, Step Over `F10`, Continue `F5`, live Variables sidebar, hover values, Debug Console eval, and `Ctrl+F5` Run Without Debugging), IntelliSense, hover docs, symbol outline, live block linter, and code snippets.
- **Notepad++**: `extensions\notepadpp\awsh-udl.xml` — User-Defined Language with transparent backgrounds compatible with both Light and Dark themes.

---

## 10. Included Example Scripts (`examples/`)

| Script | What It Demonstrates |
| :--- | :--- |
| `examples\01_basics.awsh` | Variables, arithmetic, `inc`/`dec`, `if`/`elif`/`else`, `match`/`case`, `assert` |
| `examples\02_loops_and_functions.awsh` | `import`, `for` ranges & lists, `while`/`break`/`continue`, `fn` return values |
| `examples\03_files_and_code.awsh` | Polyglot workspace analysis (`project`, `loc`, `audit`, `json_get`) |
| `examples\04_database_firedac.awsh` | FireDAC SQLite schema, seeding, querying, stats, and CSV export |
| `examples\05_ai_agent_brain.awsh` | Persistent AI memory (`mem`), tasks (`task`), knowledge base (`kb`), and Context Pack |
| `examples\06_vcl_ui_wizard.awsh` | Declarative VCL input form (`ui form`) + animated desktop toast (`ui toast`) |
| `examples\07_network_healthcheck.awsh` | Local IP, TCP latency checks (`net tcping`), and `try`/`catch` |
| `examples\08_code_edit_workflow.awsh` | Automated surgical code refactoring (`write`, `edit`, `replace`, `diff`, `outline`) |
| `examples\ui_demo_showcase.awsh` | Interactive 15-in-1 Modern Win11 UI Toolkit showcase (Studio, Table, Preview, Palette, Cards, Tabs, Toasts) |
| `examples\ui_demo_db_explorer.awsh` | Mini FireDAC SQLite GUI Explorer built in `.awsh` |
| `examples\ui_demo_agent_hub.awsh` | Interactive VCL GUI for managing AI Agent Brain memories, tasks & context packs |
