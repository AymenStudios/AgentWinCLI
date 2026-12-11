unit uMcpServer;

interface

uses
  System.SysUtils, System.JSON, uTypes;

type
  TMcpServer = class
  private
    FCtx: TExecContext;
    FInBuf: TBytes;
    FInPos: Integer;
    FInLen: Integer;
    function ReadStdInLineUTF8(out Line: string): Boolean;
    function BuildToolsList: TJSONObject;
    function BuildResourcesList: TJSONObject;
    function ReadResource(const Uri: string; out MimeType, Content: string): Boolean;
    function BuildPromptsList: TJSONObject;
    function GetPrompt(const Name: string; ArgsObj: TObject): TJSONObject;
    function CallTool(const ToolName: string; ArgsObj: TObject): TCommandResult;
    procedure SendJson(const JsonStr: string);
    procedure SendResult(const IdVal: TObject; ResultObj: TObject);
    procedure SendError(const IdVal: TObject; Code: Integer; const Msg: string);
  public
    constructor Create(ACtx: TExecContext);
    procedure Run;
  end;

procedure RegisterMcpCommands;

implementation

uses
  System.Classes, System.IOUtils, System.Generics.Collections, System.StrUtils,
  System.NetEncoding, Winapi.Windows, uConsole, uShell, uScript;

constructor TMcpServer.Create(ACtx: TExecContext);
begin
  inherited Create;
  FCtx := ACtx;
  FCtx.AgentMode := True;
  FCtx.NoColor := True;
  FCtx.Format := ofJson;
  SetLength(FInBuf, 16384);
  FInPos := 0;
  FInLen := 0;
end;

function TMcpServer.ReadStdInLineUTF8(out Line: string): Boolean;
var
  HIn: THandle;
  MS: TMemoryStream;
  BytesRead: DWORD;
  StartPos, ScanPos, ChunkLen: Integer;
begin
  Line := '';
  HIn := GetStdHandle(STD_INPUT_HANDLE);
  if HIn = INVALID_HANDLE_VALUE then Exit(False);

  MS := TMemoryStream.Create;
  try
    while True do
    begin
      if FInPos >= FInLen then
      begin
        BytesRead := 0;
        if (not ReadFile(HIn, FInBuf[0], Length(FInBuf), BytesRead, nil)) or (BytesRead = 0) then
        begin
          if MS.Size = 0 then Exit(False);
          Break;
        end;
        FInPos := 0;
        FInLen := Integer(BytesRead);
      end;

      // Bulk-scan buffer for LF (10) instead of 1-byte WriteBuffer per char
      StartPos := FInPos;
      ScanPos := FInPos;
      while (ScanPos < FInLen) and (FInBuf[ScanPos] <> 10) do
        Inc(ScanPos);

      ChunkLen := ScanPos - StartPos;
      if ChunkLen > 0 then
        MS.WriteBuffer(FInBuf[StartPos], ChunkLen);

      if ScanPos < FInLen then
      begin
        FInPos := ScanPos + 1; // consume LF
        Break;
      end;
      FInPos := FInLen;
    end;

    // Strip trailing CR if present
    if (MS.Size > 0) and (PByte(MS.Memory)[MS.Size - 1] = 13) then
      MS.SetSize(MS.Size - 1);

    if MS.Size > 0 then
    begin
      var Raw: TBytes;
      SetLength(Raw, MS.Size);
      MS.Position := 0;
      MS.ReadBuffer(Raw[0], MS.Size);
      Line := TEncoding.UTF8.GetString(Raw);
    end;
    Result := True;
  finally
    MS.Free;
  end;
end;

procedure TMcpServer.SendJson(const JsonStr: string);
begin
  TConsoleHelper.WriteOutLn(JsonStr);
end;

procedure TMcpServer.SendResult(const IdVal: TObject; ResultObj: TObject);
var
  Resp: TJSONObject;
begin
  // JSON-RPC 2.0: notifications (IdVal = nil) receive no response
  if not (IdVal is TJSONValue) then
  begin
    ResultObj.Free;
    Exit;
  end;
  Resp := TJSONObject.Create;
  try
    Resp.AddPair('jsonrpc', '2.0');
    Resp.AddPair('id', TJSONValue(IdVal).Clone as TJSONValue);
    Resp.AddPair('result', ResultObj as TJSONValue);
    SendJson(Resp.ToJSON);
  finally
    Resp.Free;
  end;
end;

procedure TMcpServer.SendError(const IdVal: TObject; Code: Integer; const Msg: string);
var
  Resp, ErrObj: TJSONObject;
begin
  // JSON-RPC 2.0: only send error with null id for Parse Error (-32700)
  if (not (IdVal is TJSONValue)) and (Code <> -32700) then
    Exit;
  Resp := TJSONObject.Create;
  try
    Resp.AddPair('jsonrpc', '2.0');
    if IdVal is TJSONValue then
      Resp.AddPair('id', TJSONValue(IdVal).Clone as TJSONValue)
    else
      Resp.AddPair('id', TJSONNull.Create);
    ErrObj := TJSONObject.Create;
    ErrObj.AddPair('code', TJSONNumber.Create(Code));
    ErrObj.AddPair('message', Msg);
    Resp.AddPair('error', ErrObj);
    SendJson(Resp.ToJSON);
  finally
    Resp.Free;
  end;
end;

function TMcpServer.BuildToolsList: TJSONObject;
var
  ToolObj, Schema, Props, P: TJSONObject;
  ToolsArr, ReqArr: TJSONArray;

  procedure AddTool(const Name, Desc: string; const PropNames, PropDescs: TArray<string>;
    const Required: TArray<string>);
  var
    I: Integer;
  begin
    ToolObj := TJSONObject.Create;
    ToolObj.AddPair('name', Name);
    ToolObj.AddPair('description', Desc);
    Schema := TJSONObject.Create;
    Schema.AddPair('type', 'object');
    Props := TJSONObject.Create;
    for I := 0 to High(PropNames) do
    begin
      P := TJSONObject.Create;
      P.AddPair('type', 'string');
      P.AddPair('description', PropDescs[I]);
      Props.AddPair(PropNames[I], P);
    end;
    Schema.AddPair('properties', Props);
    if Length(Required) > 0 then
    begin
      ReqArr := TJSONArray.Create;
      for var R in Required do ReqArr.Add(R);
      Schema.AddPair('required', ReqArr);
    end;
    ToolObj.AddPair('inputSchema', Schema);
    ToolsArr.AddElement(ToolObj);
  end;

begin
  Result := TJSONObject.Create;
  ToolsArr := TJSONArray.Create;
  Result.AddPair('tools', ToolsArr);

  AddTool('shell_exec',
    'Execute any AgentWinCLI shell command line (pipes |, chaining &&/||/;, redirects, all built-ins, and native Windows EXEs without PowerShell/CMD).',
    ['command', 'cwd'],
    ['Shell command line to run', 'Optional working directory override'],
    ['command']);

  AddTool('script_run',
    'Execute a multi-line AgentWinCLI script (.awsh) with let, math, $(cmd), if/elif/else, for, while, fn, and try/catch.',
    ['source', 'cwd'],
    ['Newline-separated script source', 'Optional working directory override'],
    ['source']);

  AddTool('file_read',
    'Read a file with line numbers and optional line range.',
    ['path', 'start', 'end'],
    ['File path', 'Optional 1-based start line', 'Optional inclusive end line'],
    ['path']);

  AddTool('file_write',
    'Create or overwrite a UTF-8 file (auto-creates parent dirs).',
    ['path', 'content'],
    ['Target file path', 'Full UTF-8 content'],
    ['path', 'content']);

  AddTool('file_edit',
    'Surgically replace exact text inside a file.',
    ['path', 'find', 'replace'],
    ['Target file path', 'Exact text to find', 'Replacement text'],
    ['path', 'find', 'replace']);

  AddTool('code_grep',
    'Recursive regex search across code files.',
    ['pattern', 'path', 'ext'],
    ['Regex pattern', 'Directory or file path (default ".")', 'Optional extension filter (e.g. ".pas")'],
    ['pattern']);

  AddTool('code_outline',
    'Extract classes, functions, procedures, and types with line numbers from a source file.',
    ['path'], ['Source code file path'], ['path']);

  AddTool('dev_docgen',
    'Generate Markdown API documentation from source code comments and declarations.',
    ['path', 'out'], ['Source directory or file (default ".")', 'Optional output markdown file'], []);

  AddTool('dev_sdd',
    'Spec-Driven Development tool: init, new <feature>, list, or check requirement traceability.',
    ['action', 'name', 'title'],
    ['init, new, list, or check', 'Feature name (for new)', 'Optional spec title'],
    ['action']);

  AddTool('dev_tdd',
    'Test-Driven Development tool: init test harness, new <testName>, or run test suite.',
    ['action', 'name'], ['init, new, or run', 'Test unit/feature name (for new)'], ['action']);

  AddTool('dev_audit',
    'Run static code quality & security audit (secrets, large files, FIXME/HACK/BUG).',
    ['path'], ['Directory to audit (default ".")'], []);

  AddTool('db_query',
    'Run a SQL SELECT query using FireDAC (SQLite, MSSQL, PG, MySQL, FB, ODBC) and return structured JSON rows.',
    ['sql', 'sqlite', 'profile', 'conn', 'limit'],
    ['SQL SELECT query', 'SQLite file path', 'Saved profile name', 'Raw FireDAC connection string', 'Max rows (default 200)'],
    ['sql']);

  AddTool('db_exec',
    'Execute a SQL DDL/DML statement inside a FireDAC transaction.',
    ['sql', 'sqlite', 'profile', 'conn'],
    ['SQL statement', 'SQLite file path', 'Saved profile name', 'Raw FireDAC connection string'],
    ['sql']);

  AddTool('db_schema',
    'List database tables or describe a table schema via FireDAC.',
    ['table', 'sqlite', 'profile', 'conn'],
    ['Table name to describe (omit to list all tables)', 'SQLite file path', 'Saved profile name', 'Raw FireDAC connection string'],
    []);

  AddTool('win_sysinfo', 'Get Windows OS, CPU, RAM, uptime, and disk space.', [], [], []);

  AddTool('ui_screenshot',
    'Capture the Windows desktop screen to a PNG image.',
    ['out'], ['Output PNG file path (default screenshot.png)'], []);

  AddTool('ui_windows',
    'List visible desktop windows (HWND, PID, class, title).',
    ['filter'], ['Optional case-insensitive title/class substring filter'], []);

  AddTool('net_tcping',
    'Test TCP port connectivity and measure latency in ms.',
    ['host', 'port'], ['Hostname or IP address', 'TCP port number'], ['host', 'port']);

  AddTool('ui_form',
    'Display a declarative VCL input form to the human user and return entered values as JSON.',
    ['title', 'fields'],
    ['Dialog title', 'Comma-separated field specs: name:type:default (types: text, number, password, check, choice with a|b|c)'],
    ['fields']);

  AddTool('ui_confirm',
    'Ask the human user a Yes/No confirmation question via native Windows dialog.',
    ['question', 'title'], ['Question text', 'Optional dialog title'], ['question']);

  AddTool('ui_toast',
    'Show an animated modern Win11 desktop toast notification with severity type and corner position.',
    ['title', 'message', 'type', 'position', 'duration'],
    ['Notification title', 'Notification message', 'info, success, warn, or error (default info)', 'bottom-right, top-right, bottom-left, top-left', 'Duration in ms (default 3000)'],
    ['title', 'message']);

  AddTool('ui_preview',
    'Open a Modern Win11 image preview window for a PNG/JPG/BMP/GIF file.',
    ['path', 'title'],
    ['Image file path to preview', 'Optional window title'],
    ['path']);

  AddTool('ui_table',
    'Display a JSON array of objects in a filterable, zebra-striped Modern Win11 data table.',
    ['file', 'title'],
    ['Path to a JSON file containing an array of objects', 'Optional window title'],
    ['file']);

  AddTool('ui_log',
    'Open a Modern Win11 live tailing log viewer window for a log file.',
    ['path', 'interval', 'title'],
    ['Path to log file to watch', 'Refresh interval in ms (default 500)', 'Optional window title'],
    ['path']);

  AddTool('ui_studio',
    'Launch the full interactive AgentWinCLI Desktop Studio GUI window.',
    ['title'],
    ['Optional window title'],
    []);

  AddTool('agent_mem_put',
    'Store or update a persistent long-term AI memory in the FireDAC SQLite brain DB.',
    ['key', 'content', 'ns', 'tags', 'importance'],
    ['Unique memory key', 'Memory text content', 'Namespace (default "default")', 'Comma-separated tags', 'Importance 1..10 (default 5)'],
    ['key', 'content']);

  AddTool('agent_mem_search',
    'Search persistent AI memories by keyword, namespace, or tag.',
    ['query', 'ns', 'tag', 'limit'],
    ['Search keyword (omit to list top memories)', 'Namespace (default "default", or "*" for all)', 'Optional tag filter', 'Max results (default 20)'],
    []);

  AddTool('agent_task_add',
    'Add a persistent task to the AI Agent FireDAC task board.',
    ['title', 'project', 'priority', 'notes'],
    ['Task title', 'Project name (default "default")', 'high, med, or low', 'Optional notes'],
    ['title']);

  AddTool('agent_task_list',
    'List tasks from the AI Agent FireDAC task board.',
    ['project', 'status'],
    ['Project name (default "default", or "*" for all)', 'Optional status filter: todo, in_progress, done, blocked'],
    []);

  AddTool('agent_task_done',
    'Mark a task as done on the AI Agent task board.',
    ['id'], ['Task numeric ID'], ['id']);

  AddTool('agent_kb_add',
    'Save a structured knowledge base article/snippet in FireDAC brain DB.',
    ['topic', 'title', 'body', 'tags'],
    ['Topic category', 'Article title', 'Article body', 'Optional comma-separated tags'],
    ['topic', 'title', 'body']);

  AddTool('agent_kb_search',
    'Search the persistent AI knowledge base.',
    ['query', 'topic'], ['Search text', 'Optional topic filter'], []);

  AddTool('agent_context',
    'Fetch a compact AI Context Pack (top memories + open tasks) from the FireDAC brain DB.',
    ['ns', 'project'], ['Memory namespace (default "default")', 'Task project (default "default")'], []);
end;

function TMcpServer.BuildResourcesList: TJSONObject;
var
  Arr: TJSONArray;

  procedure AddRes(const Uri, Name, Desc, Mime: string);
  var
    R: TJSONObject;
  begin
    R := TJSONObject.Create;
    R.AddPair('uri', Uri);
    R.AddPair('name', Name);
    R.AddPair('description', Desc);
    R.AddPair('mimeType', Mime);
    Arr.AddElement(R);
  end;

begin
  Result := TJSONObject.Create;
  Arr := TJSONArray.Create;
  Result.AddPair('resources', Arr);

  AddRes('awcli://workspace/info', 'Workspace Summary',
    'Detected tech stack, file counts, and sizes for the current working directory.', 'application/json');
  AddRes('awcli://system/info', 'Windows System Info',
    'Live OS, CPU, memory, uptime, and fixed drive metrics.', 'application/json');
  AddRes('awcli://commands/schema', 'AgentWinCLI Command Schema',
    'Complete self-describing JSON schema for every registered CLI command.', 'application/json');
  AddRes('awcli://db/profiles', 'FireDAC DB Profiles',
    'Saved FireDAC connection profiles (passwords redacted).', 'application/json');
  AddRes('awcli://agent/context', 'AI Agent Context Pack',
    'Live top memories and open tasks from the FireDAC SQLite Agent Brain DB.', 'application/json');
end;

function TMcpServer.ReadResource(const Uri: string; out MimeType, Content: string): Boolean;
begin
  Result := False;
  MimeType := 'application/json';
  Content := '';

  if Uri = 'awcli://workspace/info' then
  begin
    var Res := TShellEngine.ExecuteLine(FCtx, 'project . --json', False);
    try
      Content := TConsoleHelper.RenderResult(Res, ofJson, True, True);
      Exit(True);
    finally
      Res.FreeData;
    end;
  end
  else if Uri = 'awcli://system/info' then
  begin
    var Res := TShellEngine.ExecuteLine(FCtx, 'sysinfo --json', False);
    try
      Content := TConsoleHelper.RenderResult(Res, ofJson, True, True);
      Exit(True);
    finally
      Res.FreeData;
    end;
  end
  else if Uri = 'awcli://commands/schema' then
  begin
    var Schema := TCommandRegistry.Instance.BuildSchemaJson('');
    try
      Content := Schema.Format(2);
      Exit(True);
    finally
      Schema.Free;
    end;
  end
  else if Uri = 'awcli://db/profiles' then
  begin
    var ProfFile := TPath.Combine(TPath.Combine(TPath.GetHomePath, '.agentwincli'), 'db_profiles.json');
    if not TFile.Exists(ProfFile) then
    begin
      Content := '{}';
      Exit(True);
    end;
    var JVal := TJSONObject.ParseJSONValue(TFile.ReadAllText(ProfFile, TEncoding.UTF8));
    if (JVal <> nil) and (JVal is TJSONObject) then
    try
      for var Pair in TJSONObject(JVal) do
        if Pair.JsonValue is TJSONObject then
        begin
          var PObj := TJSONObject(Pair.JsonValue);
          if PObj.GetValue('Password') <> nil then
          begin
            PObj.RemovePair('Password').Free;
            PObj.AddPair('Password', '***REDACTED***');
          end;
        end;
      Content := JVal.Format(2);
      Exit(True);
    finally
      JVal.Free;
    end;
    JVal.Free;
    Content := '{}';
    Exit(True);
  end
  else if Uri = 'awcli://agent/context' then
  begin
    var Res := TShellEngine.ExecuteLine(FCtx, 'agent context --json', False);
    try
      Content := TConsoleHelper.RenderResult(Res, ofJson, True, True);
      Exit(True);
    finally
      Res.FreeData;
    end;
  end
  else if Uri.StartsWith('file:///', True) then
  begin
    var LocalPath := StringReplace(TNetEncoding.URL.Decode(Copy(Uri, 9, MaxInt)), '/', '\', [rfReplaceAll]);
    if TFile.Exists(LocalPath) then
    begin
      MimeType := 'text/plain';
      Content := TFile.ReadAllText(LocalPath, TEncoding.UTF8);
      Exit(True);
    end;
  end;
end;

function TMcpServer.BuildPromptsList: TJSONObject;
var
  Arr: TJSONArray;

  procedure AddPrompt(const Name, Desc: string; const ArgNames, ArgDescs: TArray<string>);
  var
    P, A: TJSONObject;
    ArgsArr: TJSONArray;
    I: Integer;
  begin
    P := TJSONObject.Create;
    P.AddPair('name', Name);
    P.AddPair('description', Desc);
    ArgsArr := TJSONArray.Create;
    for I := 0 to High(ArgNames) do
    begin
      A := TJSONObject.Create;
      A.AddPair('name', ArgNames[I]);
      A.AddPair('description', ArgDescs[I]);
      A.AddPair('required', TJSONBool.Create(True));
      ArgsArr.AddElement(A);
    end;
    P.AddPair('arguments', ArgsArr);
    Arr.AddElement(P);
  end;

begin
  Result := TJSONObject.Create;
  Arr := TJSONArray.Create;
  Result.AddPair('prompts', Arr);

  AddPrompt('sdd_spec', 'Draft a Spec-Driven Development specification with REQ/AC IDs.',
    ['feature'], ['Feature name or goal']);
  AddPrompt('tdd_cycle', 'Guide a strict Red-Green-Refactor TDD implementation cycle.',
    ['target'], ['Unit or feature to test and implement']);
  AddPrompt('code_review', 'Perform a thorough bug check, security audit, and code review.',
    ['path'], ['File or directory to review']);
  AddPrompt('db_explore', 'Inspect FireDAC database tables, schemas, and sample rows.',
    ['target'], ['SQLite path or FireDAC profile name']);
end;

function TMcpServer.GetPrompt(const Name: string; ArgsObj: TObject): TJSONObject;
var
  JArgs: TJSONObject;
  ArgVal, PromptText: string;
begin
  JArgs := ArgsObj as TJSONObject;
  ArgVal := '';
  if Name = 'sdd_spec' then
  begin
    if JArgs <> nil then JArgs.TryGetValue<string>('feature', ArgVal);
    PromptText := Format(
      'Create a Spec-Driven Development spec for "%s". Use dev_sdd(action="new", name="%s") to scaffold it, ' +
      'define clear REQ-001..REQ-00N requirements and AC-001..AC-00N acceptance criteria, then tag code with @req REQ-xxx and verify with dev_sdd(action="check").',
      [ArgVal, ArgVal]);
  end
  else if Name = 'tdd_cycle' then
  begin
    if JArgs <> nil then JArgs.TryGetValue<string>('target', ArgVal);
    PromptText := Format(
      'Follow strict TDD (Red -> Green -> Refactor) for "%s": 1) Run dev_tdd(action="new", name="%s") and write a failing test. ' +
      '2) Run dev_tdd(action="run") to confirm RED. 3) Implement minimal code to pass. 4) Re-run to confirm GREEN. 5) Refactor cleanly.',
      [ArgVal, ArgVal]);
  end
  else if Name = 'code_review' then
  begin
    if JArgs <> nil then JArgs.TryGetValue<string>('path', ArgVal);
    PromptText := Format(
      'Perform a bug check and security review on "%s": run dev_audit(path="%s"), inspect outlines with code_outline, ' +
      'check for resource/memory leaks, edge cases, and error handling.',
      [ArgVal, ArgVal]);
  end
  else if Name = 'db_explore' then
  begin
    if JArgs <> nil then JArgs.TryGetValue<string>('target', ArgVal);
    PromptText := Format(
      'Explore database "%s": call db_schema to list tables, describe key tables, and run safe read-only db_query samples.',
      [ArgVal]);
  end
  else
    Exit(nil);

  Result := TJSONObject.Create;
  Result.AddPair('description', 'AgentWinCLI workflow prompt: ' + Name);
  var Msgs := TJSONArray.Create;
  var Msg := TJSONObject.Create;
  Msg.AddPair('role', 'user');
  var Content := TJSONObject.Create;
  Content.AddPair('type', 'text');
  Content.AddPair('text', PromptText);
  Msg.AddPair('content', Content);
  Msgs.AddElement(Msg);
  Result.AddPair('messages', Msgs);
end;

function TMcpServer.CallTool(const ToolName: string; ArgsObj: TObject): TCommandResult;
var
  JArgs: TJSONObject;

  function GetArg(const Key: string; const Default: string = ''): string;
  var
    V: TJSONValue;
  begin
    if JArgs <> nil then
    begin
      V := JArgs.GetValue(Key);
      if (V <> nil) and not (V is TJSONNull) then
        Exit(V.Value);
    end;
    Result := Default;
  end;

  function QuoteArg(const S: string): string;
  begin
    // Single-quoted literal prevents $VAR/%ENV% expansion and trailing backslash issues
    Result := '''' + StringReplace(S, '''', '''"''"''', [rfReplaceAll]) + '''';
  end;

  function BuildDbConnFlags: string;
  begin
    Result := '';
    if GetArg('sqlite') <> '' then Result := Result + ' --sqlite=' + QuoteArg(GetArg('sqlite'));
    if GetArg('profile') <> '' then Result := Result + ' --profile=' + QuoteArg(GetArg('profile'));
    if GetArg('conn') <> '' then Result := Result + ' --conn=' + QuoteArg(GetArg('conn'));
  end;

var
  OldCwd, CmdLine: string;
begin
  JArgs := ArgsObj as TJSONObject;
  OldCwd := FCtx.Cwd;
  try
    if GetArg('cwd') <> '' then
      FCtx.Cwd := FCtx.ResolvePath(GetArg('cwd'));

    if ToolName = 'shell_exec' then
      CmdLine := GetArg('command')
    else if ToolName = 'script_run' then
      Exit(TScriptEngine.RunSource(FCtx, GetArg('source'), nil, False))
    else if ToolName = 'file_read' then
    begin
      CmdLine := 'cat ' + QuoteArg(GetArg('path')) + ' -n';
      if GetArg('start') <> '' then CmdLine := CmdLine + ' --start=' + GetArg('start');
      if GetArg('end') <> '' then CmdLine := CmdLine + ' --end=' + GetArg('end');
    end
    else if ToolName = 'file_write' then
    begin
      var FullPath := FCtx.ResolvePath(GetArg('path'));
      var Dir := ExtractFileDir(FullPath);
      if (Dir <> '') and not TDirectory.Exists(Dir) then
        TDirectory.CreateDirectory(Dir);
      var Content := GetArg('content');
      TFile.WriteAllText(FullPath, Content, TEncoding.UTF8);
      var JOut := TJSONObject.Create;
      JOut.AddPair('path', FullPath);
      JOut.AddPair('bytes', TJSONNumber.Create(Length(TEncoding.UTF8.GetBytes(Content))));
      Exit(TCommandResult.Ok('Wrote ' + FullPath, JOut));
    end
    else if ToolName = 'file_edit' then
      CmdLine := 'edit ' + QuoteArg(GetArg('path')) +
        ' --find=' + QuoteArg(GetArg('find')) + ' --replace=' + QuoteArg(GetArg('replace'))
    else if ToolName = 'code_grep' then
    begin
      CmdLine := 'grep ' + QuoteArg(GetArg('pattern')) + ' ' + QuoteArg(GetArg('path', '.'));
      if GetArg('ext') <> '' then CmdLine := CmdLine + ' --ext=' + QuoteArg(GetArg('ext'));
    end
    else if ToolName = 'code_outline' then
      CmdLine := 'outline ' + QuoteArg(GetArg('path'))
    else if ToolName = 'dev_docgen' then
    begin
      CmdLine := 'docgen ' + QuoteArg(GetArg('path', '.'));
      if GetArg('out') <> '' then CmdLine := CmdLine + ' --out=' + QuoteArg(GetArg('out'));
    end
    else if ToolName = 'dev_sdd' then
    begin
      CmdLine := 'sdd ' + GetArg('action', 'list');
      if GetArg('name') <> '' then CmdLine := CmdLine + ' ' + QuoteArg(GetArg('name'));
      if GetArg('title') <> '' then CmdLine := CmdLine + ' --title=' + QuoteArg(GetArg('title'));
    end
    else if ToolName = 'dev_tdd' then
    begin
      CmdLine := 'tdd ' + GetArg('action', 'run');
      if GetArg('name') <> '' then CmdLine := CmdLine + ' ' + QuoteArg(GetArg('name'));
    end
    else if ToolName = 'dev_audit' then
      CmdLine := 'audit ' + QuoteArg(GetArg('path', '.'))
    else if ToolName = 'db_query' then
    begin
      CmdLine := 'db query ' + QuoteArg(GetArg('sql')) + BuildDbConnFlags;
      if GetArg('limit') <> '' then CmdLine := CmdLine + ' --limit=' + GetArg('limit');
    end
    else if ToolName = 'db_exec' then
      CmdLine := 'db exec ' + QuoteArg(GetArg('sql')) + BuildDbConnFlags
    else if ToolName = 'db_schema' then
    begin
      if GetArg('table') <> '' then
        CmdLine := 'db describe ' + QuoteArg(GetArg('table')) + BuildDbConnFlags
      else
        CmdLine := 'db tables' + BuildDbConnFlags;
    end
    else if ToolName = 'win_sysinfo' then
      CmdLine := 'sysinfo'
    else if ToolName = 'ui_screenshot' then
      CmdLine := 'ui screenshot --out=' + QuoteArg(GetArg('out', 'screenshot.png'))
    else if ToolName = 'ui_windows' then
    begin
      CmdLine := 'ui windows';
      if GetArg('filter') <> '' then CmdLine := CmdLine + ' --filter=' + QuoteArg(GetArg('filter'));
    end
    else if ToolName = 'net_tcping' then
      CmdLine := 'net tcping ' + QuoteArg(GetArg('host')) + ' ' + GetArg('port')
    else if ToolName = 'ui_form' then
      CmdLine := 'ui form --title=' + QuoteArg(GetArg('title', 'AgentWinCLI Form')) +
        ' --fields=' + QuoteArg(GetArg('fields'))
    else if ToolName = 'ui_confirm' then
      CmdLine := 'ui confirm ' + QuoteArg(GetArg('question')) +
        ' --title=' + QuoteArg(GetArg('title', 'Confirm'))
    else if ToolName = 'ui_toast' then
      CmdLine := 'ui toast ' + QuoteArg(GetArg('title')) + ' ' + QuoteArg(GetArg('message')) +
        ' --type=' + QuoteArg(GetArg('type', 'info')) +
        ' --position=' + QuoteArg(GetArg('position', 'bottom-right')) +
        ' --duration=' + GetArg('duration', '3000')
    else if ToolName = 'ui_preview' then
      CmdLine := 'ui preview ' + QuoteArg(GetArg('path')) +
        ' --title=' + QuoteArg(GetArg('title', 'Image Preview'))
    else if ToolName = 'ui_table' then
      CmdLine := 'ui table ' + QuoteArg(GetArg('file')) +
        ' --title=' + QuoteArg(GetArg('title', 'Data Table'))
    else if ToolName = 'ui_log' then
      CmdLine := 'ui log ' + QuoteArg(GetArg('path')) +
        ' --interval=' + GetArg('interval', '500') +
        ' --title=' + QuoteArg(GetArg('title', 'Live Log Viewer'))
    else if ToolName = 'ui_studio' then
      CmdLine := 'ui studio --title=' + QuoteArg(GetArg('title', 'AgentWinCLI Desktop Studio'))
    else if ToolName = 'agent_mem_put' then
      CmdLine := 'mem put ' + QuoteArg(GetArg('key')) + ' --content=' + QuoteArg(GetArg('content')) +
        ' --ns=' + QuoteArg(GetArg('ns', 'default')) +
        ' --tags=' + QuoteArg(GetArg('tags', '')) +
        ' --importance=' + GetArg('importance', '5')
    else if ToolName = 'agent_mem_search' then
    begin
      if GetArg('query') <> '' then
        CmdLine := 'mem search ' + QuoteArg(GetArg('query'))
      else
        CmdLine := 'mem list';
      CmdLine := CmdLine + ' --ns=' + QuoteArg(GetArg('ns', 'default')) +
        ' --limit=' + GetArg('limit', '20');
      if GetArg('tag') <> '' then CmdLine := CmdLine + ' --tag=' + QuoteArg(GetArg('tag'));
    end
    else if ToolName = 'agent_task_add' then
    begin
      CmdLine := 'task add ' + QuoteArg(GetArg('title')) +
        ' --project=' + QuoteArg(GetArg('project', 'default')) +
        ' --priority=' + QuoteArg(GetArg('priority', 'med'));
      if GetArg('notes') <> '' then CmdLine := CmdLine + ' --notes=' + QuoteArg(GetArg('notes'));
    end
    else if ToolName = 'agent_task_list' then
    begin
      CmdLine := 'task list --project=' + QuoteArg(GetArg('project', 'default'));
      if GetArg('status') <> '' then CmdLine := CmdLine + ' --status=' + QuoteArg(GetArg('status'));
    end
    else if ToolName = 'agent_task_done' then
      CmdLine := 'task done ' + GetArg('id')
    else if ToolName = 'agent_kb_add' then
      CmdLine := 'kb add ' + QuoteArg(GetArg('topic')) + ' ' + QuoteArg(GetArg('title')) +
        ' --body=' + QuoteArg(GetArg('body')) + ' --tags=' + QuoteArg(GetArg('tags', ''))
    else if ToolName = 'agent_kb_search' then
    begin
      if GetArg('query') <> '' then CmdLine := 'kb search ' + QuoteArg(GetArg('query'))
      else CmdLine := 'kb list';
      if GetArg('topic') <> '' then CmdLine := CmdLine + ' --topic=' + QuoteArg(GetArg('topic'));
    end
    else if ToolName = 'agent_context' then
      CmdLine := 'agent context --ns=' + QuoteArg(GetArg('ns', 'default')) +
        ' --project=' + QuoteArg(GetArg('project', 'default'))
    else
      Exit(TCommandResult.Fail('Unknown MCP tool: ' + ToolName));

    Result := TShellEngine.ExecuteLine(FCtx, CmdLine, False);
  finally
    FCtx.Cwd := OldCwd;
  end;
end;

procedure TMcpServer.Run;
var
  Line, Method: string;
  ReqVal: TJSONValue;
  ReqObj, ParamsObj: TJSONObject;
  IdVal: TJSONValue;
begin
  while ReadStdInLineUTF8(Line) do
  begin
    Line := Trim(Line);
    if Line = '' then Continue;

    ReqVal := TJSONObject.ParseJSONValue(Line);
    if (ReqVal = nil) or not (ReqVal is TJSONObject) then
    begin
      ReqVal.Free;
      SendError(nil, -32700, 'Parse error');
      Continue;
    end;

    ReqObj := TJSONObject(ReqVal);
    try
      IdVal := ReqObj.GetValue('id');
      try
      if not ReqObj.TryGetValue<string>('method', Method) then
      begin
        if IdVal <> nil then
          SendError(IdVal, -32600, 'Invalid Request: missing method');
        Continue;
      end;

      if Method = 'initialize' then
      begin
        var ResObj := TJSONObject.Create;
        ResObj.AddPair('protocolVersion', '2024-11-05');
        var Caps := TJSONObject.Create;
        Caps.AddPair('tools', TJSONObject.Create);
        Caps.AddPair('resources', TJSONObject.Create);
        Caps.AddPair('prompts', TJSONObject.Create);
        Caps.AddPair('logging', TJSONObject.Create);
        ResObj.AddPair('capabilities', Caps);
        var Info := TJSONObject.Create;
        Info.AddPair('name', APP_NAME);
        Info.AddPair('version', APP_VERSION);
        ResObj.AddPair('serverInfo', Info);
        ResObj.AddPair('instructions',
          'AgentWinCLI (awcli) provides native Windows shell execution, polyglot code/SE tools, FireDAC databases, ' +
          'persistent AI Agent Brain memory/tasks/KB, and Modern Win11 VCL GUI tools. ' +
          'Read awcli://agent/context at session start to restore memories and open tasks.');
        SendResult(IdVal, ResObj);
      end
      else if Method.StartsWith('notifications/') then
      begin
        // JSON-RPC notifications receive no response
      end
      else if (Method = 'ping') or (Method = 'logging/setLevel') then
      begin
        SendResult(IdVal, TJSONObject.Create);
      end
      else if Method = 'tools/list' then
      begin
        SendResult(IdVal, BuildToolsList);
      end
      else if Method = 'tools/call' then
      begin
        if not ReqObj.TryGetValue<TJSONObject>('params', ParamsObj) then
        begin
          SendError(IdVal, -32602, 'Missing params');
          Continue;
        end;
        var ToolName := '';
        ParamsObj.TryGetValue<string>('name', ToolName);
        var ToolArgs: TJSONObject := nil;
        ParamsObj.TryGetValue<TJSONObject>('arguments', ToolArgs);

        var CmdRes := CallTool(ToolName, ToolArgs);
        try
          var Payload := TConsoleHelper.RenderResult(CmdRes, ofJson, True, False);
          var ResObj := TJSONObject.Create;
          var ContentArr := TJSONArray.Create;
          var TextItem := TJSONObject.Create;
          TextItem.AddPair('type', 'text');
          TextItem.AddPair('text', Payload);
          ContentArr.AddElement(TextItem);
          ResObj.AddPair('content', ContentArr);
          ResObj.AddPair('isError', TJSONBool.Create(not CmdRes.Success));
          SendResult(IdVal, ResObj);
        finally
          CmdRes.FreeData;
        end;
      end
      else if Method = 'resources/list' then
      begin
        SendResult(IdVal, BuildResourcesList);
      end
      else if Method = 'resources/templates/list' then
      begin
        var ResObj := TJSONObject.Create;
        var Arr := TJSONArray.Create;
        var Tpl := TJSONObject.Create;
        Tpl.AddPair('uriTemplate', 'file:///{path}');
        Tpl.AddPair('name', 'Local Workspace File');
        Tpl.AddPair('description', 'Read any local UTF-8 file by absolute Windows path.');
        Tpl.AddPair('mimeType', 'text/plain');
        Arr.AddElement(Tpl);
        ResObj.AddPair('resourceTemplates', Arr);
        SendResult(IdVal, ResObj);
      end
      else if Method = 'resources/read' then
      begin
        if not ReqObj.TryGetValue<TJSONObject>('params', ParamsObj) then
        begin
          SendError(IdVal, -32602, 'Missing params');
          Continue;
        end;
        var Uri := '';
        ParamsObj.TryGetValue<string>('uri', Uri);
        var Mime, Content: string;
        if not ReadResource(Uri, Mime, Content) then
        begin
          SendError(IdVal, -32002, 'Resource not found: ' + Uri);
          Continue;
        end;
        var ResObj := TJSONObject.Create;
        var Arr := TJSONArray.Create;
        var Item := TJSONObject.Create;
        Item.AddPair('uri', Uri);
        Item.AddPair('mimeType', Mime);
        Item.AddPair('text', Content);
        Arr.AddElement(Item);
        ResObj.AddPair('contents', Arr);
        SendResult(IdVal, ResObj);
      end
      else if Method = 'prompts/list' then
      begin
        SendResult(IdVal, BuildPromptsList);
      end
      else if Method = 'prompts/get' then
      begin
        if not ReqObj.TryGetValue<TJSONObject>('params', ParamsObj) then
        begin
          SendError(IdVal, -32602, 'Missing params');
          Continue;
        end;
        var PName := '';
        ParamsObj.TryGetValue<string>('name', PName);
        var PArgs: TJSONObject := nil;
        ParamsObj.TryGetValue<TJSONObject>('arguments', PArgs);
        var PromptObj := GetPrompt(PName, PArgs);
        if PromptObj = nil then
          SendError(IdVal, -32602, 'Unknown prompt: ' + PName)
        else
          SendResult(IdVal, PromptObj);
      end
      else if IdVal <> nil then
        SendError(IdVal, -32601, 'Method not found: ' + Method);
      except
        on E: Exception do
          if IdVal <> nil then
            SendError(IdVal, -32603, 'Internal error: ' + E.Message);
      end;
    finally
      ReqObj.Free;
    end;
  end;
end;

{ ============================================================================
  MCP AI Agent Auto-Detection & Installer (awcli mcp status|install|uninstall)
  ============================================================================ }

type
  TMcpAgentTarget = record
    Name: string;
    DetectPath: string;
    ConfigPath: string;
    RootKey: string;      // 'mcpServers' or 'servers'
    IncludeTypeStdio: Boolean;
  end;

function GetMcpAgentTargets: TArray<TMcpAgentTarget>;
var
  UserProf, AppData: string;
  procedure AddT(const AName, ADetect, AConfig, ARoot: string; AStdio: Boolean = False);
  var
    Idx: Integer;
  begin
    Idx := Length(Result);
    SetLength(Result, Idx + 1);
    Result[Idx].Name := AName;
    Result[Idx].DetectPath := ADetect;
    Result[Idx].ConfigPath := AConfig;
    Result[Idx].RootKey := ARoot;
    Result[Idx].IncludeTypeStdio := AStdio;
  end;
begin
  UserProf := GetEnvironmentVariable('USERPROFILE');
  AppData := GetEnvironmentVariable('APPDATA');
  SetLength(Result, 0);

  AddT('Antigravity',
    TPath.Combine(UserProf, '.gemini\antigravity'),
    TPath.Combine(UserProf, '.gemini\antigravity\mcp_config.json'),
    'mcpServers');
  AddT('Claude Desktop',
    TPath.Combine(AppData, 'Claude'),
    TPath.Combine(AppData, 'Claude\claude_desktop_config.json'),
    'mcpServers');
  AddT('Claude Code',
    TPath.Combine(UserProf, '.claude'),
    TPath.Combine(UserProf, '.claude.json'),
    'mcpServers');
  AddT('Cursor',
    TPath.Combine(UserProf, '.cursor'),
    TPath.Combine(UserProf, '.cursor\mcp.json'),
    'mcpServers');
  AddT('Windsurf',
    TPath.Combine(UserProf, '.codeium\windsurf'),
    TPath.Combine(UserProf, '.codeium\windsurf\mcp_config.json'),
    'mcpServers');
  AddT('VS Code',
    TPath.Combine(AppData, 'Code\User'),
    TPath.Combine(AppData, 'Code\User\mcp.json'),
    'servers', True);
  AddT('Cline (VS Code)',
    TPath.Combine(AppData, 'Code\User\globalStorage\saoudrizwan.claude-dev'),
    TPath.Combine(AppData, 'Code\User\globalStorage\saoudrizwan.claude-dev\settings\cline_mcp_settings.json'),
    'mcpServers');
  AddT('Roo Code (VS Code)',
    TPath.Combine(AppData, 'Code\User\globalStorage\rooveterinaryinc.roo-cline'),
    TPath.Combine(AppData, 'Code\User\globalStorage\rooveterinaryinc.roo-cline\settings\mcp_settings.json'),
    'mcpServers');
end;

function IsAgentDetected(const T: TMcpAgentTarget): Boolean;
begin
  Result := TDirectory.Exists(T.DetectPath) or TFile.Exists(T.ConfigPath);
end;

function IsMcpConfigured(const T: TMcpAgentTarget): Boolean;
var
  JVal: TJSONValue;
  RootObj, ServersObj: TJSONObject;
begin
  Result := False;
  if not TFile.Exists(T.ConfigPath) then Exit;
  try
    JVal := TJSONObject.ParseJSONValue(TFile.ReadAllText(T.ConfigPath, TEncoding.UTF8));
  except
    Exit;
  end;
  if JVal = nil then Exit;
  try
    if JVal is TJSONObject then
    begin
      RootObj := TJSONObject(JVal);
      if RootObj.TryGetValue<TJSONObject>(T.RootKey, ServersObj) then
        Result := ServersObj.GetValue('agentwincli') <> nil;
    end;
  finally
    JVal.Free;
  end;
end;

function InstallMcpForTarget(const T: TMcpAgentTarget; const ExeCmd: string; out ErrMsg: string): Boolean;
var
  RootObj, ServersObj, EntryObj: TJSONObject;
  JVal: TJSONValue;
  ArgsArr: TJSONArray;
  Dir: string;
  OldPair: TJSONPair;
begin
  Result := False;
  ErrMsg := '';
  RootObj := nil;
  try
    if TFile.Exists(T.ConfigPath) then
    begin
      JVal := TJSONObject.ParseJSONValue(TFile.ReadAllText(T.ConfigPath, TEncoding.UTF8));
      if (JVal <> nil) and (JVal is TJSONObject) then
        RootObj := TJSONObject(JVal)
      else
      begin
        JVal.Free;
        RootObj := TJSONObject.Create;
      end;
    end
    else
      RootObj := TJSONObject.Create;

    if not RootObj.TryGetValue<TJSONObject>(T.RootKey, ServersObj) then
    begin
      RootObj.RemovePair(T.RootKey).Free;
      ServersObj := TJSONObject.Create;
      RootObj.AddPair(T.RootKey, ServersObj);
    end;

    OldPair := ServersObj.RemovePair('agentwincli');
    OldPair.Free;

    EntryObj := TJSONObject.Create;
    if T.IncludeTypeStdio then
      EntryObj.AddPair('type', 'stdio');
    EntryObj.AddPair('command', ExeCmd);
    ArgsArr := TJSONArray.Create;
    ArgsArr.Add('mcp');
    EntryObj.AddPair('args', ArgsArr);
    ServersObj.AddPair('agentwincli', EntryObj);

    Dir := TPath.GetDirectoryName(T.ConfigPath);
    if (Dir <> '') and not TDirectory.Exists(Dir) then
      TDirectory.CreateDirectory(Dir);

    TFile.WriteAllText(T.ConfigPath, RootObj.Format(2) + sLineBreak, TEncoding.UTF8);
    Result := True;
  except
    on E: Exception do
      ErrMsg := E.Message;
  end;
  RootObj.Free;
end;

function UninstallMcpForTarget(const T: TMcpAgentTarget; out Changed: Boolean; out ErrMsg: string): Boolean;
var
  JVal: TJSONValue;
  RootObj, ServersObj: TJSONObject;
  OldPair: TJSONPair;
begin
  Result := True;
  Changed := False;
  ErrMsg := '';
  if not TFile.Exists(T.ConfigPath) then Exit;
  JVal := TJSONObject.ParseJSONValue(TFile.ReadAllText(T.ConfigPath, TEncoding.UTF8));
  if JVal = nil then Exit;
  try
    if JVal is TJSONObject then
    begin
      RootObj := TJSONObject(JVal);
      if RootObj.TryGetValue<TJSONObject>(T.RootKey, ServersObj) then
      begin
        OldPair := ServersObj.RemovePair('agentwincli');
        if OldPair <> nil then
        begin
          OldPair.Free;
          TFile.WriteAllText(T.ConfigPath, RootObj.Format(2) + sLineBreak, TEncoding.UTF8);
          Changed := True;
        end;
      end;
    end;
  except
    on E: Exception do
    begin
      Result := False;
      ErrMsg := E.Message;
    end;
  end;
  JVal.Free;
end;

function CmdMcp(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Action, ExeCmd, ErrMsg: string;
  Targets: TArray<TMcpAgentTarget>;
  T: TMcpAgentTarget;
  Arr: TJSONArray;
  Item, OutObj: TJSONObject;
  DetectedCount, InstalledCount, RemovedCount: Integer;
  Detected, Configured, Changed, ForceAll: Boolean;
  SB: TStringBuilder;
  McpSrv: TMcpServer;
begin
  Action := LowerCase(Args.Positional(0, 'serve'));
  if Action = 'serve' then
  begin
    McpSrv := TMcpServer.Create(Ctx);
    try
      McpSrv.Run;
    finally
      McpSrv.Free;
    end;
    Exit(TCommandResult.Ok('MCP session ended'));
  end;

  Targets := GetMcpAgentTargets;
  ForceAll := Args.HasFlag('all');
  ExeCmd := Args.FlagValue('exe', '', '');
  if ExeCmd = '' then
    ExeCmd := ParamStr(0);

  if Action = 'status' then
  begin
    Arr := TJSONArray.Create;
    SB := TStringBuilder.Create;
    DetectedCount := 0;
    InstalledCount := 0;
    try
      for T in Targets do
      begin
        Detected := IsAgentDetected(T);
        Configured := IsMcpConfigured(T);
        if Detected then Inc(DetectedCount);
        if Configured then Inc(InstalledCount);

        Item := TJSONObject.Create;
        Item.AddPair('agent', T.Name);
        Item.AddPair('detected', TJSONBool.Create(Detected));
        Item.AddPair('configured', TJSONBool.Create(Configured));
        Item.AddPair('configPath', T.ConfigPath);
        Arr.AddElement(Item);

        SB.AppendFormat('%-18s | Detected: %-3s | MCP Installed: %-3s | %s',
          [T.Name, IfThen(Detected, 'Yes', 'No'), IfThen(Configured, 'Yes', 'No'), T.ConfigPath]);
        SB.AppendLine;
      end;

      OutObj := TJSONObject.Create;
      OutObj.AddPair('detectedCount', TJSONNumber.Create(DetectedCount));
      OutObj.AddPair('configuredCount', TJSONNumber.Create(InstalledCount));
      OutObj.AddPair('agents', Arr);
      Result := TCommandResult.Ok(SB.ToString.TrimRight, OutObj);
    finally
      SB.Free;
    end;
    Exit;
  end;

  if Action = 'install' then
  begin
    Arr := TJSONArray.Create;
    SB := TStringBuilder.Create;
    DetectedCount := 0;
    InstalledCount := 0;
    try
      for T in Targets do
      begin
        Detected := IsAgentDetected(T);
        if not Detected and not ForceAll then Continue;
        Inc(DetectedCount);

        Item := TJSONObject.Create;
        Item.AddPair('agent', T.Name);
        Item.AddPair('configPath', T.ConfigPath);
        if InstallMcpForTarget(T, ExeCmd, ErrMsg) then
        begin
          Inc(InstalledCount);
          Item.AddPair('installed', TJSONBool.Create(True));
          SB.AppendLine(Format('[OK]   %-18s -> %s', [T.Name, T.ConfigPath]));
        end
        else
        begin
          Item.AddPair('installed', TJSONBool.Create(False));
          Item.AddPair('error', ErrMsg);
          SB.AppendLine(Format('[ERR]  %-18s -> %s', [T.Name, ErrMsg]));
        end;
        Arr.AddElement(Item);
      end;

      if DetectedCount = 0 then
        SB.AppendLine('No supported AI agent clients detected. Pass --all to write default configs.');

      OutObj := TJSONObject.Create;
      OutObj.AddPair('command', ExeCmd);
      OutObj.AddPair('detectedCount', TJSONNumber.Create(DetectedCount));
      OutObj.AddPair('installedCount', TJSONNumber.Create(InstalledCount));
      OutObj.AddPair('results', Arr);
      Result := TCommandResult.Ok(SB.ToString.TrimRight, OutObj);
    finally
      SB.Free;
    end;
    Exit;
  end;

  if Action = 'uninstall' then
  begin
    Arr := TJSONArray.Create;
    SB := TStringBuilder.Create;
    RemovedCount := 0;
    try
      for T in Targets do
      begin
        if not TFile.Exists(T.ConfigPath) then Continue;
        if UninstallMcpForTarget(T, Changed, ErrMsg) and Changed then
        begin
          Inc(RemovedCount);
          Item := TJSONObject.Create;
          Item.AddPair('agent', T.Name);
          Item.AddPair('configPath', T.ConfigPath);
          Item.AddPair('removed', TJSONBool.Create(True));
          Arr.AddElement(Item);
          SB.AppendLine(Format('[REMOVED] %-18s -> %s', [T.Name, T.ConfigPath]));
        end;
      end;

      if RemovedCount = 0 then
        SB.AppendLine('No AgentWinCLI MCP entries found to remove.');

      OutObj := TJSONObject.Create;
      OutObj.AddPair('removedCount', TJSONNumber.Create(RemovedCount));
      OutObj.AddPair('results', Arr);
      Result := TCommandResult.Ok(SB.ToString.TrimRight, OutObj);
    finally
      SB.Free;
    end;
    Exit;
  end;

  Result := TCommandResult.Fail('Usage: mcp [serve|status|install|uninstall] [--exe=path] [--all]', 2);
end;

procedure RegisterMcpCommands;
var
  M: TCommandMeta;
begin
  M := Default(TCommandMeta);
  M.Name := 'mcp';
  M.Category := 'agent';
  M.Summary := 'Start MCP 2024-11-05 stdio server or auto-install MCP config for detected AI agents';
  M.Usage := 'mcp [serve|status|install|uninstall] [--exe=path] [--all]';
  TCommandRegistry.Instance.RegisterCommand(M, CmdMcp);
end;

end.
