// AgentWinCLI (.awsh) VS Code Extension — Language + Inline Run/Debug Adapter
// Developed by Aymen Abdelouahab (Atlasco Polytechnology)
// Zero external dependencies — uses built-in Node.js + VS Code API only.

const vscode = require('vscode');
const { execFile, spawn } = require('child_process');
const fs = require('fs');
const path = require('path');

const DOCS = {
  let: '**let** `name = expr` — Declare or update a script variable.',
  set: '**set** `name = expr` — Alias for `let`.',
  unset: '**unset** `name` — Remove a script variable.',
  inc: '**inc** `var [amount]` — Increment a numeric variable (default +1).',
  dec: '**dec** `var [amount]` — Decrement a numeric variable (default -1).',
  if: '**if** `<condition>` ... `elif` ... `else` ... `end` — Conditional branching.',
  match: '**match** `<expr>` `case <val>` ... `default` ... `end` — Pattern matching block.',
  for: '**for** `item in 1..10 | a,b,c | $(cmd)` ... `end` — Loop over ranges, lists, or command lines.',
  while: '**while** `<condition>` ... `end` — Loop while condition is truthy (max 100k guard).',
  fn: '**fn** `name(arg1, arg2)` ... `return expr` ... `end` — Define a reusable function.',
  try: '**try** ... `catch err` ... `end` — Catch command errors safely.',
  assert: '**assert** `<condition> -- message` — Fail with exit code 1 if condition is false.',
  import: '**import** `"path\\to\\helpers.awsh"` — Load functions/variables from another `.awsh` script.',
  len: '`len(s)` — Returns string length.',
  upper: '`upper(s)` — Converts string to UPPERCASE.',
  lower: '`lower(s)` — Converts string to lowercase.',
  trim: '`trim(s)` — Trims leading/trailing whitespace.',
  replace: '`replace(s, old, new)` — Replaces all occurrences of `old` with `new`.',
  contains: '`contains(s, sub)` — Returns `true` if `s` contains `sub`.',
  startswith: '`startswith(s, prefix)` — Returns `true` if `s` starts with `prefix`.',
  endswith: '`endswith(s, suffix)` — Returns `true` if `s` ends with `suffix`.',
  substr: '`substr(s, start, count)` — 1-based substring extraction.',
  regex_match: '`regex_match(s, pattern)` — Returns `true` if regex matches `s`.',
  regex_replace: '`regex_replace(s, pattern, repl)` — Regex replacement.',
  count_lines: '`count_lines(s)` — Counts lines in a multiline string.',
  exists: '`exists(path)` — Returns `true` if file or directory exists.',
  isfile: '`isfile(path)` — Returns `true` if path is a file.',
  isdir: '`isdir(path)` — Returns `true` if path is a directory.',
  read: '`read(path)` — Reads entire UTF-8 file contents.',
  path_join: '`path_join(a, b)` — Combines two filesystem paths.',
  basename: '`basename(path)` — Extracts filename from path.',
  dirname: '`dirname(path)` — Extracts directory from path.',
  ext: '`ext(path)` — Extracts file extension.',
  env: '`env(name)` — Reads a Windows environment variable.',
  json_get: '`json_get(jsonStr, path)` — Queries a JSON string (e.g. `data.items[0].name`).',
  now: '`now()` — Current ISO-8601 timestamp.',
  date: '`date()` — Current date (`yyyy-mm-dd`).',
  uuid: '`uuid()` — Generates a new RFC-4122 UUID.',
  ui: '**ui** `<studio|table|preview|log|form|toast|palette|card|tabs|pick|multi|json|grid|diff|view|edit|dashboard|progress|screenshot|windows|focus|window|about>` — Modern Win11 Fluent Dark VCL UI Toolkit.',
  db: '**db** `<drivers|profile|use|test|tables|views|indexes|describe|count|stats|sample|query|exec|dump|import|export>` — FireDAC multi-database suite.',
  mem: '**mem** `<put|get|search|list|del|export>` — Persistent FireDAC SQLite AI long-term memory.',
  task: '**task** `<add|list|update|done|del>` — Persistent AI Agent task board.',
  kb: '**kb** `<add|search|list|get|del>` — Persistent AI Knowledge Base.',
  agent: '**agent** `<status|log|history|context>` — AI Brain stats, episodic trace, and Context Pack.',
  net: '**net** `<ports|dns|ip|tcping|scan|ping|download|serve>` — Native Windows networking toolkit.',
  mcp: '**mcp** `[status|install|uninstall]` — Start MCP 2024-11-05 stdio server (no args) or auto-configure detected AI agents.',
  terminal: '**terminal** `<install|uninstall|status>` — Manage the Windows Terminal profile for AgentWinCLI.',
  update: '**update** `<check|install|notes> [--portable] [--silent] [--force]` — Self-update AgentWinCLI directly from GitHub Releases.',
  sdd: '**sdd** `<init|new|list|check>` — Spec-Driven Development scaffolding & requirement traceability.',
  tdd: '**tdd** `<init|new|run>` — Test-Driven Development harness & runner.',
  audit: '**audit** `[dir]` — Static security & code quality audit.'
};

const SUBCOMMANDS = {
  ui: ['studio', 'launcher', 'table', 'preview', 'log', 'form', 'toast', 'palette', 'card', 'tabs', 'pick', 'multi', 'msg', 'confirm', 'prompt', 'json', 'grid', 'diff', 'view', 'edit', 'dashboard', 'progress', 'color', 'font', 'open', 'save', 'folder', 'screenshot', 'monitors', 'windows', 'focus', 'window', 'about'],
  db: ['drivers', 'profile', 'use', 'test', 'tables', 'views', 'indexes', 'describe', 'count', 'stats', 'sample', 'query', 'exec', 'dump', 'import', 'export'],
  mem: ['put', 'get', 'search', 'list', 'del', 'export'],
  task: ['add', 'list', 'update', 'done', 'del'],
  kb: ['add', 'search', 'list', 'get', 'del'],
  agent: ['status', 'log', 'history', 'context'],
  net: ['ports', 'dns', 'ip', 'tcping', 'scan', 'ping', 'download', 'serve'],
  mcp: ['status', 'install', 'uninstall'],
  terminal: ['install', 'uninstall', 'status'],
  update: ['check', 'install', 'notes', 'status'],
  sdd: ['init', 'new', 'list', 'check'],
  tdd: ['init', 'new', 'run'],
  adr: ['new', 'list'],
  json: ['fmt', 'minify', 'validate', 'keys', 'get'],
  eol: ['check', 'fix'],
  reg: ['list', 'get', 'set', 'del'],
  svc: ['list', 'status', 'start', 'stop']
};

const KEYWORDS = ['let', 'set', 'unset', 'inc', 'dec', 'if', 'elif', 'else', 'match', 'case', 'default', 'for', 'in', 'while', 'break', 'continue', 'fn', 'return', 'try', 'catch', 'end', 'assert', 'import', 'true', 'false'];
const BUILTIN_FUNCS = ['len', 'upper', 'lower', 'trim', 'replace', 'contains', 'startswith', 'endswith', 'substr', 'regex_match', 'regex_replace', 'count_lines', 'exists', 'isfile', 'isdir', 'read', 'path_join', 'basename', 'dirname', 'ext', 'env', 'json_get', 'int', 'str', 'min', 'max', 'abs', 'now', 'date', 'uuid'];
const COMMANDS = ['ls', 'cd', 'pwd', 'tree', 'cat', 'head', 'tail', 'stat', 'write', 'edit', 'cp', 'mv', 'rm', 'mkdir', 'touch', 'find', 'hash', 'diff', 'zip', 'unzip', 'du', 'sort', 'uniq', 'exists', 'eol', 'grep', 'replace', 'outline', 'wc', 'json', 'project', 'git', 'build', 'todo', 'loc', 'encode', 'decode', 'uuid', 'ini', 'delphi', 'docgen', 'sdd', 'tdd', 'adr', 'changelog', 'audit', 'db', 'mem', 'task', 'kb', 'agent', 'ui', 'net', 'http', 'reg', 'svc', 'terminal', 'update', 'mcp', 'ps', 'kill', 'sysinfo', 'clip', 'env', 'path', 'which', 'echo', 'alias', 'history', 'sleep', 'exec', 'run', 'eval', 'vars', 'help', 'version', 'clear', 'exit'];

function getExePath() {
  return vscode.workspace.getConfiguration('awcli').get('executablePath', 'awcli') || 'awcli';
}

function getOrCreateTerminal(name, cwd) {
  let term = vscode.window.terminals.find(t => t.name === name);
  if (!term) {
    term = vscode.window.createTerminal({ name, cwd });
  }
  term.show(true);
  return term;
}

function stripAnsi(s) {
  return s.replace(/\x1B\[[0-9;]*[A-Za-z]/g, '');
}

/**
 * Parse a .awsh script into top-level executable statements/blocks with 1-based line numbers.
 */
function parseTopLevelStatements(sourceText) {
  const lines = sourceText.split(/\r?\n/);
  const stmts = [];
  const openerRe = /^(if|for|while|fn|match|try)\b/i;
  let depth = 0;
  let buf = [];
  let startLine = 1;

  for (let i = 0; i < lines.length; i++) {
    const raw = lines[i];
    const trimmed = raw.trim();
    const noComment = trimmed.replace(/#.*$/, '').trim();

    if (depth === 0) {
      if (!noComment) continue;
      if (openerRe.test(noComment)) {
        depth = 1;
        startLine = i + 1;
        buf = [raw];
      } else {
        stmts.push({ startLine: i + 1, endLine: i + 1, text: raw });
      }
    } else {
      buf.push(raw);
      if (openerRe.test(noComment)) {
        depth++;
      } else if (/^end\b/i.test(noComment)) {
        depth--;
        if (depth === 0) {
          stmts.push({ startLine, endLine: i + 1, text: buf.join('\n') });
          buf = [];
        }
      }
    }
  }
  if (buf.length > 0) {
    stmts.push({ startLine, endLine: lines.length, text: buf.join('\n') });
  }
  return stmts;
}

/**
 * Native zero-dependency VS Code Inline Debug Adapter for AgentWinCLI (.awsh) scripts.
 * Supports:
 *   - Run Without Debugging (Ctrl+F5): streams full `awcli -f` execution
 *   - Interactive Debugging (F5): breakpoints, Stop on Entry, Continue, Step Over,
 *     live Variables inspector (`vars --json`), Call Stack, and Debug Console evaluation!
 */
class AwshDebugSession {
  constructor() {
    this._sendEmitter = new vscode.EventEmitter();
    this.onDidSendMessage = this._sendEmitter.event;
    this._seq = 1;
    this._breakpoints = new Map(); // normalizedPath -> Set<line>
    this._stmts = [];
    this._stmtIdx = 0;
    this._program = '';
    this._cwd = '';
    this._exe = 'awcli';
    this._proc = null;
    this._buf = '';
    this._pendingResolve = null;
    this._pendingSentinel = null;
    this._sentinelCounter = 0;
    this._varsCache = {};
    this._terminated = false;
  }

  _send(msg) {
    msg.seq = this._seq++;
    this._sendEmitter.fire(msg);
  }

  _respond(req, body = {}) {
    this._send({ type: 'response', request_seq: req.seq, success: true, command: req.command, body });
  }

  _respondError(req, message) {
    this._send({ type: 'response', request_seq: req.seq, success: false, command: req.command, message });
  }

  _event(event, body = {}) {
    this._send({ type: 'event', event, body });
  }

  _output(text, category = 'stdout') {
    if (!text) return;
    this._event('output', { category, output: text });
  }

  _normPath(p) {
    return path.resolve(p || '').toLowerCase();
  }

  handleMessage(msg) {
    if (msg.type !== 'request') return;
    switch (msg.command) {
      case 'initialize':
        this._respond(msg, {
          supportsConfigurationDoneRequest: true,
          supportsEvaluateForHovers: true,
          supportsTerminateRequest: true
        });
        this._event('initialized');
        break;

      case 'setBreakpoints': {
        const srcPath = this._normPath(msg.arguments?.source?.path);
        const reqBps = msg.arguments?.breakpoints || [];
        const bpSet = new Set();
        const verified = reqBps.map(bp => {
          bpSet.add(bp.line);
          return { verified: true, line: bp.line };
        });
        this._breakpoints.set(srcPath, bpSet);
        this._respond(msg, { breakpoints: verified });
        break;
      }

      case 'configurationDone':
        this._respond(msg);
        break;

      case 'launch':
        this._handleLaunch(msg);
        break;

      case 'threads':
        this._respond(msg, { threads: [{ id: 1, name: 'awsh main' }] });
        break;

      case 'stackTrace': {
        const cur = this._stmts[this._stmtIdx] || this._stmts[this._stmts.length - 1];
        const line = cur ? cur.startLine : 1;
        this._respond(msg, {
          stackFrames: [{
            id: 1,
            name: path.basename(this._program || 'script.awsh'),
            source: { name: path.basename(this._program || 'script.awsh'), path: this._program },
            line,
            column: 1
          }],
          totalFrames: 1
        });
        break;
      }

      case 'scopes':
        this._respond(msg, {
          scopes: [{ name: 'Script Variables', variablesReference: 1, expensive: false }]
        });
        break;

      case 'variables': {
        const vars = Object.entries(this._varsCache).map(([k, v]) => ({
          name: '$' + k,
          value: String(v),
          type: typeof v,
          variablesReference: 0
        }));
        this._respond(msg, { variables: vars });
        break;
      }

      case 'continue':
        this._respond(msg, { allThreadsContinued: true });
        this._runUntilBreakpoint();
        break;

      case 'next':
      case 'stepIn':
        this._respond(msg);
        this._stepOne();
        break;

      case 'evaluate':
        this._handleEvaluate(msg);
        break;

      case 'disconnect':
      case 'terminate':
        this._cleanup();
        this._respond(msg);
        break;

      default:
        this._respond(msg);
        break;
    }
  }

  async _handleLaunch(req) {
    const args = req.arguments || {};
    this._program = args.program || '';
    this._cwd = args.cwd || (this._program ? path.dirname(this._program) : process.cwd());
    this._exe = args.executablePath || getExePath();
    const scriptArgs = Array.isArray(args.args) ? args.args : [];

    if (!this._program || !fs.existsSync(this._program)) {
      this._respondError(req, `Script file not found: ${this._program}`);
      this._event('terminated');
      return;
    }

    // Mode A: Run Without Debugging (Ctrl+F5) -> fast direct `awcli -f`
    if (args.noDebug) {
      this._respond(req);
      this._output(`[awcli] Running ${this._program}\r\n`, 'console');
      const child = spawn(this._exe, ['-f', this._program, ...scriptArgs], {
        cwd: this._cwd,
        windowsHide: true
      });
      this._proc = child;
      child.stdout.on('data', d => this._output(d.toString('utf8'), 'stdout'));
      child.stderr.on('data', d => this._output(d.toString('utf8'), 'stderr'));
      child.on('error', err => {
        this._output(`[awcli] Failed to start "${this._exe}": ${err.message}\r\n`, 'stderr');
        this._event('terminated');
      });
      child.on('close', code => {
        this._output(`\r\n[awcli] Exited with code ${code ?? 0}\r\n`, 'console');
        this._event('exited', { exitCode: code ?? 0 });
        this._event('terminated');
      });
      return;
    }

    // Mode B: Interactive Step Debugger (F5)
    try {
      const content = fs.readFileSync(this._program, 'utf8');
      this._stmts = parseTopLevelStatements(content);
      this._stmtIdx = 0;
    } catch (e) {
      this._respondError(req, `Failed to read script: ${e.message}`);
      this._event('terminated');
      return;
    }

    this._proc = spawn(this._exe, [], { cwd: this._cwd, windowsHide: true });
    this._proc.stdout.on('data', chunk => {
      this._buf += stripAnsi(chunk.toString('utf8'));
      this._checkSentinel();
    });
    this._proc.stderr.on('data', chunk => {
      this._output(chunk.toString('utf8'), 'stderr');
    });
    this._proc.on('error', err => {
      this._output(`[awcli] Failed to start "${this._exe}": ${err.message}\r\n`, 'stderr');
      this._event('terminated');
    });
    this._proc.on('close', code => {
      if (!this._terminated) {
        this._terminated = true;
        this._event('exited', { exitCode: code ?? 0 });
        this._event('terminated');
      }
    });

    this._respond(req);
    this._output(`[awcli] Debugging ${this._program}\r\n`, 'console');

    // Sync initial REPL banner & seed $0, $#, $1..$N
    await this._execRepl('');
    const initLines = [
      `let 0 = "${this._program.replace(/"/g, '\\"')}"`,
      `let # = ${scriptArgs.length}`
    ];
    scriptArgs.forEach((a, i) => initLines.push(`let ${i + 1} = "${String(a).replace(/"/g, '\\"')}"`));
    await this._execRepl(initLines.join('\n'));
    await this._refreshVars();

    if (this._stmts.length === 0) {
      this._finishDebug();
      return;
    }

    if (args.stopOnEntry !== false) {
      this._event('stopped', { reason: 'entry', threadId: 1 });
    } else {
      this._runUntilBreakpoint();
    }
  }

  _checkSentinel() {
    if (!this._pendingSentinel || !this._pendingResolve) return;
    const idx = this._buf.indexOf(this._pendingSentinel);
    if (idx !== -1) {
      const captured = this._buf.slice(0, idx);
      this._buf = this._buf.slice(idx + this._pendingSentinel.length);
      const resolve = this._pendingResolve;
      this._pendingSentinel = null;
      this._pendingResolve = null;
      resolve(captured);
    }
  }

  _execRepl(code) {
    return new Promise((resolve) => {
      if (!this._proc || this._terminated) return resolve('');
      const sentinel = `__AWSH_DBG_MARK_${++this._sentinelCounter}__`;
      this._pendingSentinel = sentinel;
      this._pendingResolve = resolve;
      const payload = (code ? code + '\n' : '') + `echo ${sentinel}\n`;
      try {
        this._proc.stdin.write(payload, 'utf8');
      } catch {
        this._pendingSentinel = null;
        this._pendingResolve = null;
        resolve('');
      }
    });
  }

  _cleanReplOutput(raw) {
    // Remove REPL prompt prefixes like "awcli D:\... > " or "... > "
    return raw
      .split(/\r?\n/)
      .map(l => l.replace(/^(awcli\s+.*?\s+>\s*|\.\.\.\s+>\s*)+/, ''))
      .filter(l => !/^AgentWinCLI v\d/.test(l) && !/^By Aymen Abdelouahab/.test(l))
      .join('\r\n')
      .trim();
  }

  async _refreshVars() {
    const raw = await this._execRepl('vars --json');
    const clean = this._cleanReplOutput(raw);
    const start = clean.indexOf('{');
    const end = clean.lastIndexOf('}');
    if (start !== -1 && end > start) {
      try {
        const obj = JSON.parse(clean.slice(start, end + 1));
        if (obj && obj.data && typeof obj.data === 'object') {
          this._varsCache = obj.data;
        }
      } catch {
        // ignore parse errors
      }
    }
  }

  _hasBreakpointOn(stmt) {
    const bpSet = this._breakpoints.get(this._normPath(this._program));
    if (!bpSet || bpSet.size === 0) return false;
    for (let ln = stmt.startLine; ln <= stmt.endLine; ln++) {
      if (bpSet.has(ln)) return true;
    }
    return false;
  }

  async _executeCurrentStatement() {
    if (this._stmtIdx >= this._stmts.length) return false;
    const stmt = this._stmts[this._stmtIdx++];
    const raw = await this._execRepl(stmt.text);
    const clean = this._cleanReplOutput(raw);
    if (clean) this._output(clean + '\r\n', 'stdout');
    await this._refreshVars();
    return true;
  }

  async _stepOne() {
    if (this._stmtIdx >= this._stmts.length) {
      this._finishDebug();
      return;
    }
    await this._executeCurrentStatement();
    if (this._stmtIdx >= this._stmts.length) {
      this._finishDebug();
    } else {
      this._event('stopped', { reason: 'step', threadId: 1 });
    }
  }

  async _runUntilBreakpoint() {
    while (this._stmtIdx < this._stmts.length && !this._terminated) {
      await this._executeCurrentStatement();
      if (this._stmtIdx < this._stmts.length && this._hasBreakpointOn(this._stmts[this._stmtIdx])) {
        this._event('stopped', { reason: 'breakpoint', threadId: 1 });
        return;
      }
    }
    this._finishDebug();
  }

  async _handleEvaluate(req) {
    const expr = (req.arguments?.expression || '').trim();
    if (!expr) {
      this._respond(req, { result: '', variablesReference: 0 });
      return;
    }
    // Quick variable lookup for hover ($var or var)
    const bare = expr.startsWith('$') ? expr.slice(1) : expr;
    if (req.arguments?.context === 'hover' && Object.prototype.hasOwnProperty.call(this._varsCache, bare)) {
      this._respond(req, { result: String(this._varsCache[bare]), variablesReference: 0 });
      return;
    }
    if (this._proc && !this._terminated) {
      const raw = await this._execRepl(expr);
      const clean = this._cleanReplOutput(raw);
      await this._refreshVars();
      this._respond(req, { result: clean || '(ok)', variablesReference: 0 });
    } else {
      this._respond(req, { result: '(not running)', variablesReference: 0 });
    }
  }

  _finishDebug() {
    if (this._terminated) return;
    this._terminated = true;
    this._output('[awcli] Script finished.\r\n', 'console');
    this._cleanup();
    this._event('exited', { exitCode: 0 });
    this._event('terminated');
  }

  _cleanup() {
    if (this._proc) {
      try { this._proc.kill(); } catch {}
      this._proc = null;
    }
  }

  dispose() {
    this._cleanup();
    this._sendEmitter.dispose();
  }
}

function updateDiagnostics(doc, collection) {
  if (!doc || doc.languageId !== 'awsh') return;
  if (!vscode.workspace.getConfiguration('awcli').get('enableDiagnostics', true)) {
    collection.delete(doc.uri);
    return;
  }

  const diags = [];
  const stack = [];
  const openers = /^(if|for|while|fn|match|try)\b/i;

  for (let i = 0; i < doc.lineCount; i++) {
    const raw = doc.lineAt(i).text;
    const trimmed = raw.replace(/#.*$/, '').trim();
    if (!trimmed) continue;

    if (openers.test(trimmed)) {
      const kw = trimmed.split(/\s+/)[0].toLowerCase();
      stack.push({ kw, line: i });
    } else if (/^end\b/i.test(trimmed)) {
      if (stack.length === 0) {
        diags.push(new vscode.Diagnostic(
          new vscode.Range(i, 0, i, raw.length),
          'Unexpected `end` with no matching opening block (`if`, `for`, `while`, `fn`, `match`, `try`).',
          vscode.DiagnosticSeverity.Error
        ));
      } else {
        stack.pop();
      }
    }
  }

  for (const unclosed of stack) {
    const lineText = doc.lineAt(unclosed.line).text;
    diags.push(new vscode.Diagnostic(
      new vscode.Range(unclosed.line, 0, unclosed.line, lineText.length),
      `Unclosed \`${unclosed.kw}\` block — missing matching \`end\`.`,
      vscode.DiagnosticSeverity.Error
    ));
  }

  collection.set(doc.uri, diags);
}

function activate(context) {
  const diagCollection = vscode.languages.createDiagnosticCollection('awsh');
  context.subscriptions.push(diagCollection);

  // Register Inline Debug Adapter & Configuration Provider for .awsh (F5 / Ctrl+F5)
  context.subscriptions.push(
    vscode.debug.registerDebugConfigurationProvider('awsh', {
      resolveDebugConfiguration(folder, config) {
        if (!config.type && !config.request && !config.name) {
          const editor = vscode.window.activeTextEditor;
          if (editor && editor.document.languageId === 'awsh') {
            config.type = 'awsh';
            config.name = 'Debug .awsh Script';
            config.request = 'launch';
            config.program = editor.document.fileName;
            config.cwd = folder ? folder.uri.fsPath : path.dirname(editor.document.fileName);
            config.stopOnEntry = true;
          }
        }
        if (!config.program) {
          vscode.window.showInformationMessage('Open an .awsh script file to run or debug.');
          return undefined;
        }
        return config;
      }
    })
  );

  context.subscriptions.push(
    vscode.debug.registerDebugAdapterDescriptorFactory('awsh', {
      createDebugAdapterDescriptor() {
        return new vscode.DebugAdapterInlineImplementation(new AwshDebugSession());
      }
    })
  );

  // 1. Run .awsh script
  context.subscriptions.push(
    vscode.commands.registerCommand('awcli.runScript', async (uri) => {
      let filePath = uri && uri.fsPath ? uri.fsPath : null;
      if (!filePath && vscode.window.activeTextEditor) {
        const doc = vscode.window.activeTextEditor.document;
        if (doc.isDirty) await doc.save();
        filePath = doc.fileName;
      }
      if (!filePath) {
        vscode.window.showWarningMessage('Open or select an .awsh script file first.');
        return;
      }
      const exe = getExePath();
      const term = getOrCreateTerminal('AgentWinCLI', path.dirname(filePath));
      term.sendText(`"${exe}" -f "${filePath}"`);
    })
  );

  // 2. Debug .awsh script (launches VS Code debugger directly)
  context.subscriptions.push(
    vscode.commands.registerCommand('awcli.debugScript', async (uri) => {
      let filePath = uri && uri.fsPath ? uri.fsPath : null;
      if (!filePath && vscode.window.activeTextEditor) {
        const doc = vscode.window.activeTextEditor.document;
        if (doc.isDirty) await doc.save();
        filePath = doc.fileName;
      }
      if (!filePath) {
        vscode.window.showWarningMessage('Open or select an .awsh script file first.');
        return;
      }
      const folder = vscode.workspace.workspaceFolders?.[0];
      await vscode.debug.startDebugging(folder, {
        type: 'awsh',
        request: 'launch',
        name: `Debug ${path.basename(filePath)}`,
        program: filePath,
        cwd: folder ? folder.uri.fsPath : path.dirname(filePath),
        stopOnEntry: true
      });
    })
  );

  // 3. Open AgentWinCLI interactive shell
  context.subscriptions.push(
    vscode.commands.registerCommand('awcli.openShell', () => {
      const exe = getExePath();
      const cwd = vscode.workspace.workspaceFolders?.[0]?.uri.fsPath;
      const term = vscode.window.createTerminal({ name: 'AgentWinCLI Shell', shellPath: exe, cwd });
      term.show(true);
    })
  );

  // 4. Launch Desktop Studio
  context.subscriptions.push(
    vscode.commands.registerCommand('awcli.openStudio', () => {
      const exe = getExePath();
      const cwd = vscode.workspace.workspaceFolders?.[0]?.uri.fsPath;
      execFile(exe, ['ui', 'studio'], { cwd }, (err) => {
        if (err) {
          vscode.window.showErrorMessage(`Failed to launch AgentWinCLI Studio: ${err.message}`);
        }
      });
    })
  );

  // 5. Auto-install MCP for detected AI agents
  context.subscriptions.push(
    vscode.commands.registerCommand('awcli.installMcp', () => {
      const exe = getExePath();
      execFile(exe, ['mcp', 'install', '--json'], (err, stdout, stderr) => {
        if (err) {
          vscode.window.showErrorMessage(`MCP Auto-Install failed: ${stderr || err.message}`);
          return;
        }
        try {
          const parsed = JSON.parse(stdout);
          const count = parsed?.data?.installedCount ?? 0;
          vscode.window.showInformationMessage(`AgentWinCLI MCP configured for ${count} detected AI agent(s).`);
        } catch {
          vscode.window.showInformationMessage('AgentWinCLI MCP auto-install completed.');
        }
      });
    })
  );

  // 6. Check MCP status
  context.subscriptions.push(
    vscode.commands.registerCommand('awcli.checkMcp', () => {
      const exe = getExePath();
      const term = getOrCreateTerminal('AgentWinCLI');
      term.sendText(`"${exe}" mcp status`);
    })
  );

  // 7. Hover documentation provider
  context.subscriptions.push(
    vscode.languages.registerHoverProvider('awsh', {
      provideHover(doc, pos) {
        const range = doc.getWordRangeAtPosition(pos, /[A-Za-z_][A-Za-z0-9_]*/);
        if (!range) return null;
        const word = doc.getText(range).toLowerCase();
        if (DOCS[word]) {
          return new vscode.Hover(new vscode.MarkdownString(DOCS[word]), range);
        }
        return null;
      }
    })
  );

  // 8. IntelliSense completion provider
  context.subscriptions.push(
    vscode.languages.registerCompletionItemProvider('awsh', {
      provideCompletionItems(doc, pos) {
        const linePrefix = doc.lineAt(pos).text.slice(0, pos.character).trimStart();
        const parts = linePrefix.split(/\s+/);

        if (parts.length === 2 && SUBCOMMANDS[parts[0].toLowerCase()]) {
          return SUBCOMMANDS[parts[0].toLowerCase()].map(sub => {
            const item = new vscode.CompletionItem(sub, vscode.CompletionItemKind.Method);
            item.detail = `${parts[0]} ${sub}`;
            return item;
          });
        }

        const items = [];
        for (const kw of KEYWORDS) {
          const it = new vscode.CompletionItem(kw, vscode.CompletionItemKind.Keyword);
          if (DOCS[kw]) it.documentation = new vscode.MarkdownString(DOCS[kw]);
          items.push(it);
        }
        for (const fn of BUILTIN_FUNCS) {
          const it = new vscode.CompletionItem(fn, vscode.CompletionItemKind.Function);
          it.insertText = new vscode.SnippetString(`${fn}($1)`);
          if (DOCS[fn]) it.documentation = new vscode.MarkdownString(DOCS[fn]);
          items.push(it);
        }
        for (const cmd of COMMANDS) {
          const it = new vscode.CompletionItem(cmd, vscode.CompletionItemKind.Module);
          if (DOCS[cmd]) it.documentation = new vscode.MarkdownString(DOCS[cmd]);
          items.push(it);
        }
        return items;
      }
    }, ' ')
  );

  // 9. Document Symbol Provider (Outline view for fn & let/set)
  context.subscriptions.push(
    vscode.languages.registerDocumentSymbolProvider('awsh', {
      provideDocumentSymbols(doc) {
        const symbols = [];
        for (let i = 0; i < doc.lineCount; i++) {
          const text = doc.lineAt(i).text;
          const fnMatch = text.match(/^\s*fn\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)/i);
          if (fnMatch) {
            const range = new vscode.Range(i, 0, i, text.length);
            symbols.push(new vscode.DocumentSymbol(
              fnMatch[1],
              `(${fnMatch[2].trim()})`,
              vscode.SymbolKind.Function,
              range,
              range
            ));
            continue;
          }
          const varMatch = text.match(/^\s*(?:let|set)\s+([A-Za-z_][A-Za-z0-9_]*)\s*=/i);
          if (varMatch) {
            const range = new vscode.Range(i, 0, i, text.length);
            symbols.push(new vscode.DocumentSymbol(
              varMatch[1],
              'variable',
              vscode.SymbolKind.Variable,
              range,
              range
            ));
          }
        }
        return symbols;
      }
    })
  );

  // 10. Live block-balance diagnostics
  if (vscode.window.activeTextEditor) {
    updateDiagnostics(vscode.window.activeTextEditor.document, diagCollection);
  }
  context.subscriptions.push(
    vscode.workspace.onDidOpenTextDocument(doc => updateDiagnostics(doc, diagCollection)),
    vscode.workspace.onDidChangeTextDocument(e => updateDiagnostics(e.document, diagCollection)),
    vscode.workspace.onDidCloseTextDocument(doc => diagCollection.delete(doc.uri))
  );
}

function deactivate() {}

module.exports = { activate, deactivate };
