unit uCmdSystem;

interface

procedure RegisterSystemCommands;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.JSON,
  System.Generics.Collections, System.StrUtils, System.Math,
  Winapi.Windows, Winapi.TlHelp32, Winapi.PsAPI,
  uTypes, uConsole, uShell, uScript;

function CmdHelp(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Filter, CurCat: string;
  Cmds: TArray<TRegisteredCommand>;
  Cmd: TRegisteredCommand;
  SB: TStringBuilder;
  SchemaJson: TJSONObject;
begin
  Filter := Args.Positional(0, '');
  SchemaJson := TCommandRegistry.Instance.BuildSchemaJson(Filter);

  if Filter <> '' then
  begin
    Cmd := TCommandRegistry.Instance.Find(Filter);
    if Cmd = nil then
    begin
      SchemaJson.Free;
      Exit(TCommandResult.Fail('Unknown command: ' + Filter));
    end;
    SB := TStringBuilder.Create;
    try
      SB.AppendLine(TConsoleHelper.Colorize(Cmd.Meta.Name, ANSI_BOLD + ANSI_CYAN, Ctx.NoColor) +
        ' (' + Cmd.Meta.Category + ')');
      SB.AppendLine('  ' + Cmd.Meta.Summary);
      SB.AppendLine('Usage: ' + Cmd.Meta.Usage);
      if Length(Cmd.Meta.Examples) > 0 then
      begin
        SB.AppendLine('Examples:');
        for var Ex in Cmd.Meta.Examples do
          SB.AppendLine('  ' + Ex);
      end;
      Result := TCommandResult.Ok(SB.ToString, SchemaJson);
    finally
      SB.Free;
    end;
    Exit;
  end;

  Cmds := TCommandRegistry.Instance.AllCommands;
  SB := TStringBuilder.Create;
  try
    SB.AppendLine(TConsoleHelper.Colorize(Format('%s v%s — Command Reference',
      [APP_NAME, APP_VERSION]), ANSI_BOLD + ANSI_CYAN, Ctx.NoColor));
    SB.AppendLine('Global flags: --json | --ndjson | --plain | --table | --no-color');
    SB.AppendLine;

    CurCat := '';
    for Cmd in Cmds do
    begin
      if Cmd.Meta.Category <> CurCat then
      begin
        CurCat := Cmd.Meta.Category;
        SB.AppendLine(TConsoleHelper.Colorize('[' + UpperCase(CurCat) + ']', ANSI_BOLD + ANSI_YELLOW, Ctx.NoColor));
      end;
      SB.AppendLine(Format('  %-12s %s', [Cmd.Meta.Name, Cmd.Meta.Summary]));
    end;
    Result := TCommandResult.Ok(SB.ToString, SchemaJson);
  finally
    SB.Free;
  end;
end;

function CmdVersion(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  JObj: TJSONObject;
begin
  JObj := TJSONObject.Create;
  JObj.AddPair('name', APP_NAME);
  JObj.AddPair('version', APP_VERSION);
  JObj.AddPair('author', APP_AUTHOR);
  JObj.AddPair('company', APP_COMPANY);
  JObj.AddPair('platform', {$IFDEF WIN64}'Win64'{$ELSE}'Win32'{$ENDIF});
  Result := TCommandResult.Ok(Format('%s v%s (%s)' + sLineBreak + 'Developed by %s — %s',
    [APP_NAME, APP_VERSION, {$IFDEF WIN64}'Win64'{$ELSE}'Win32'{$ENDIF}, APP_AUTHOR, APP_COMPANY]), JObj);
end;

function CmdExit(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
begin
  Ctx.ShouldExit := True;
  Result := TCommandResult.Ok('');
end;

function CmdClear(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
begin
  TConsoleHelper.ClearScreen;
  Result := TCommandResult.Ok('');
end;

function CmdEcho(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Text: string;
  JObj: TJSONObject;
begin
  Text := string.Join(' ', Args.PositionalsFrom(0));
  JObj := TJSONObject.Create;
  JObj.AddPair('text', Text);
  Result := TCommandResult.Ok(Text, JObj);
end;

function CmdEnv(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Sub, Name, Val: string;
  EnvBlock, P: PChar;
  Entry, K, V: string;
  EqPos: Integer;
  JObj: TJSONObject;
  Rows: TList<TArray<string>>;
begin
  Sub := LowerCase(Args.Positional(0, 'list'));

  if Sub = 'get' then
  begin
    Name := Args.Positional(1);
    if Name = '' then Exit(TCommandResult.Fail('Usage: env get <NAME>'));
    Val := Ctx.GetEnvVar(Name);
    JObj := TJSONObject.Create;
    JObj.AddPair('name', Name);
    JObj.AddPair('value', Val);
    Exit(TCommandResult.Ok(Val, JObj));
  end
  else if Sub = 'set' then
  begin
    Name := Args.Positional(1);
    Val := Args.Positional(2);
    if Name = '' then Exit(TCommandResult.Fail('Usage: env set <NAME> <VALUE>'));
    Ctx.SetEnvVar(Name, Val);
    JObj := TJSONObject.Create;
    JObj.AddPair('name', Name);
    JObj.AddPair('value', Val);
    Exit(TCommandResult.Ok(Format('%s=%s', [Name, Val]), JObj));
  end
  else if Sub = 'unset' then
  begin
    Name := Args.Positional(1);
    if Name = '' then Exit(TCommandResult.Fail('Usage: env unset <NAME>'));
    Ctx.UnsetEnvVar(Name);
    Exit(TCommandResult.Ok('Unset ' + Name));
  end;

  // list or search
  var Filter := '';
  if Sub = 'search' then
    Filter := LowerCase(Args.Positional(1, ''));

  JObj := TJSONObject.Create;
  Rows := TList<TArray<string>>.Create;
  EnvBlock := GetEnvironmentStrings;
  try
    if EnvBlock <> nil then
    try
      P := EnvBlock;
      while P^ <> #0 do
      begin
        Entry := string(P);
        Inc(P, Length(Entry) + 1);
        if Entry.StartsWith('=') then Continue;
        EqPos := Pos('=', Entry);
        if EqPos > 1 then
        begin
          K := Copy(Entry, 1, EqPos - 1);
          V := Copy(Entry, EqPos + 1, MaxInt);
          if (Filter <> '') and (Pos(Filter, LowerCase(K)) = 0) and (Pos(Filter, LowerCase(V)) = 0) then
            Continue;
          JObj.AddPair(K, V);
          Rows.Add([K, V]);
        end;
      end;
    finally
      FreeEnvironmentStrings(EnvBlock);
    end;
    Result := TCommandResult.Ok(
      TConsoleHelper.RenderTable(['VARIABLE', 'VALUE'], Rows.ToArray, Ctx.NoColor), JObj);
  finally
    Rows.Free;
  end;
end;

function CmdPath(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Parts: TArray<string>;
  JArr: TJSONArray;
  Rows: TList<TArray<string>>;
  P: string;
  Exists: Boolean;
begin
  if Args.HasFlag('add') then
  begin
    var AddDir := Ctx.ResolvePath(Args.FlagValue('add'));
    Ctx.SetEnvVar('PATH', AddDir + ';' + Ctx.GetEnvVar('PATH'));
    Exit(TCommandResult.Ok('Prepended to session PATH: ' + AddDir));
  end;

  Parts := Ctx.GetEnvVar('PATH').Split([';']);
  JArr := TJSONArray.Create;
  Rows := TList<TArray<string>>.Create;
  try
    for P in Parts do
    begin
      var Trimmed := Trim(P);
      if Trimmed = '' then Continue;
      Exists := TDirectory.Exists(Trimmed);
      var JItem := TJSONObject.Create;
      JItem.AddPair('path', Trimmed);
      JItem.AddPair('exists', TJSONBool.Create(Exists));
      JArr.AddElement(JItem);
      Rows.Add([IfThen(Exists, 'OK', 'MISSING'), Trimmed]);
    end;
    Result := TCommandResult.Ok(
      TConsoleHelper.RenderTable(['STATUS', 'DIRECTORY'], Rows.ToArray, Ctx.NoColor), JArr);
  finally
    Rows.Free;
  end;
end;

function CmdWhich(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Name, PathEnv, Dir, Candidate, Ext: string;
  JObj: TJSONObject;
const
  Exts: array[0..3] of string = ('.exe', '.cmd', '.bat', '.com');
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: which <command>'));
  Name := Args.Positional(0);

  if TCommandRegistry.Instance.Find(Name) <> nil then
  begin
    JObj := TJSONObject.Create;
    JObj.AddPair('command', Name);
    JObj.AddPair('type', 'builtin');
    Exit(TCommandResult.Ok(Name + ': AgentWinCLI built-in command', JObj));
  end;

  PathEnv := Ctx.GetEnvVar('PATH');
  for Dir in PathEnv.Split([';']) do
  begin
    if Trim(Dir) = '' then Continue;
    Candidate := TPath.Combine(Trim(Dir), Name);
    if TFile.Exists(Candidate) then
    begin
      JObj := TJSONObject.Create;
      JObj.AddPair('command', Name);
      JObj.AddPair('type', 'external');
      JObj.AddPair('path', Candidate);
      Exit(TCommandResult.Ok(Candidate, JObj));
    end;
    for Ext in Exts do
      if TFile.Exists(Candidate + Ext) then
      begin
        JObj := TJSONObject.Create;
        JObj.AddPair('command', Name);
        JObj.AddPair('type', 'external');
        JObj.AddPair('path', Candidate + Ext);
        Exit(TCommandResult.Ok(Candidate + Ext, JObj));
      end;
  end;

  Result := TCommandResult.Fail('Not found: ' + Name);
end;

function CmdPs(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Snap: THandle;
  PE: TProcessEntry32;
  Filter: string;
  JArr: TJSONArray;
  Rows: TList<TArray<string>>;
  HProc: THandle;
  PMC: TProcessMemoryCounters;
  MemBytes: Int64;
begin
  Filter := LowerCase(Args.FlagValue('filter', 'f', Args.Positional(0, '')));

  Snap := CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if Snap = INVALID_HANDLE_VALUE then
    Exit(TCommandResult.Fail('CreateToolhelp32Snapshot failed'));

  JArr := TJSONArray.Create;
  Rows := TList<TArray<string>>.Create;
  try
    PE.dwSize := SizeOf(PE);
    if Process32First(Snap, PE) then
    repeat
      var ExeName := string(PE.szExeFile);
      if (Filter <> '') and (Pos(Filter, LowerCase(ExeName)) = 0) then
        Continue;

      MemBytes := 0;
      const PROCESS_QUERY_LIMITED_INFO = DWORD($1000);
      HProc := OpenProcess(PROCESS_QUERY_LIMITED_INFO or PROCESS_VM_READ, False, PE.th32ProcessID);
      if HProc <> 0 then
      try
        ZeroMemory(@PMC, SizeOf(PMC));
        PMC.cb := SizeOf(PMC);
        if GetProcessMemoryInfo(HProc, @PMC, SizeOf(PMC)) then
          MemBytes := PMC.WorkingSetSize;
      finally
        CloseHandle(HProc);
      end;

      var JItem := TJSONObject.Create;
      JItem.AddPair('pid', TJSONNumber.Create(PE.th32ProcessID));
      JItem.AddPair('ppid', TJSONNumber.Create(PE.th32ParentProcessID));
      JItem.AddPair('threads', TJSONNumber.Create(PE.cntThreads));
      JItem.AddPair('memoryBytes', TJSONNumber.Create(MemBytes));
      JItem.AddPair('name', ExeName);
      JArr.AddElement(JItem);

      Rows.Add([
        IntToStr(PE.th32ProcessID),
        IntToStr(PE.th32ParentProcessID),
        IntToStr(PE.cntThreads),
        IfThen(MemBytes > 0, FormatBytes(MemBytes), '-'),
        ExeName
      ]);
    until not Process32Next(Snap, PE);

    Result := TCommandResult.Ok(
      TConsoleHelper.RenderTable(['PID', 'PPID', 'THREADS', 'MEMORY', 'NAME'],
        Rows.ToArray, Ctx.NoColor), JArr);
  finally
    CloseHandle(Snap);
    Rows.Free;
  end;
end;

function CmdKill(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Pid: DWORD;
  HProc: THandle;
  JObj: TJSONObject;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: kill <pid>'));

  if not TryStrToUInt(Args.Positional(0), Pid) then
    Exit(TCommandResult.Fail('Invalid PID: ' + Args.Positional(0)));

  HProc := OpenProcess(PROCESS_TERMINATE, False, Pid);
  if HProc = 0 then
    Exit(TCommandResult.Fail(Format('Cannot open PID %d: %s', [Pid, SysErrorMessage(GetLastError)])));
  try
    if not TerminateProcess(HProc, 1) then
      Exit(TCommandResult.Fail(Format('Failed to terminate PID %d: %s', [Pid, SysErrorMessage(GetLastError)])));
  finally
    CloseHandle(HProc);
  end;

  JObj := TJSONObject.Create;
  JObj.AddPair('pid', TJSONNumber.Create(Pid));
  JObj.AddPair('terminated', TJSONBool.Create(True));
  Result := TCommandResult.Ok(Format('Terminated process %d', [Pid]), JObj);
end;

function CmdSysInfo(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  SI: TSystemInfo;
  MS: TMemoryStatusEx;
  CompName, UserName: array[0..255] of Char;
  BufLen: DWORD;
  UptimeSec: UInt64;
  JObj: TJSONObject;
  DrivesArr: TJSONArray;
  SB: TStringBuilder;
  DriveBitMask: DWORD;
  I: Integer;
  DriveRoot: string;
  FreeAvail, TotalBytes, TotalFree: Int64;
begin
  GetNativeSystemInfo(SI);
  ZeroMemory(@MS, SizeOf(MS));
  MS.dwLength := SizeOf(MS);
  GlobalMemoryStatusEx(MS);

  BufLen := Length(CompName);
  if not GetComputerName(CompName, BufLen) then CompName[0] := #0;
  BufLen := Length(UserName);
  if not GetUserName(UserName, BufLen) then UserName[0] := #0;

  UptimeSec := GetTickCount64 div 1000;

  JObj := TJSONObject.Create;
  JObj.AddPair('hostname', string(CompName));
  JObj.AddPair('username', string(UserName));
  JObj.AddPair('os', TOSVersion.ToString);
  JObj.AddPair('cpuCount', TJSONNumber.Create(SI.dwNumberOfProcessors));
  JObj.AddPair('memoryTotalBytes', TJSONNumber.Create(Int64(MS.ullTotalPhys)));
  JObj.AddPair('memoryAvailBytes', TJSONNumber.Create(Int64(MS.ullAvailPhys)));
  JObj.AddPair('memoryLoadPct', TJSONNumber.Create(MS.dwMemoryLoad));
  JObj.AddPair('uptimeSeconds', TJSONNumber.Create(Int64(UptimeSec)));

  DrivesArr := TJSONArray.Create;
  JObj.AddPair('drives', DrivesArr);

  SB := TStringBuilder.Create;
  try
    SB.AppendLine('Host:     ' + string(CompName));
    SB.AppendLine('User:     ' + string(UserName));
    SB.AppendLine('OS:       ' + TOSVersion.ToString);
    SB.AppendLine(Format('CPUs:     %d logical processors', [SI.dwNumberOfProcessors]));
    SB.AppendLine(Format('Memory:   %s free / %s total (%d%% used)',
      [FormatBytes(MS.ullAvailPhys), FormatBytes(MS.ullTotalPhys), MS.dwMemoryLoad]));
    SB.AppendLine(Format('Uptime:   %d hours, %d minutes',
      [UptimeSec div 3600, (UptimeSec mod 3600) div 60]));
    SB.AppendLine('Drives:');

    DriveBitMask := GetLogicalDrives;
    for I := 0 to 25 do
    begin
      if (DriveBitMask and (1 shl I)) <> 0 then
      begin
        DriveRoot := Char(Ord('A') + I) + ':\';
        if GetDriveType(PChar(DriveRoot)) = DRIVE_FIXED then
        begin
          if GetDiskFreeSpaceEx(PChar(DriveRoot), FreeAvail, TotalBytes, @TotalFree) then
          begin
            var DObj := TJSONObject.Create;
            DObj.AddPair('drive', DriveRoot);
            DObj.AddPair('totalBytes', TJSONNumber.Create(TotalBytes));
            DObj.AddPair('freeBytes', TJSONNumber.Create(FreeAvail));
            DrivesArr.AddElement(DObj);
            SB.AppendLine(Format('  %s  %s free / %s total',
              [DriveRoot, FormatBytes(FreeAvail), FormatBytes(TotalBytes)]));
          end;
        end;
      end;
    end;

    Result := TCommandResult.Ok(SB.ToString, JObj);
  finally
    SB.Free;
  end;
end;

function CmdClip(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Action, Text: string;
  HData: THandle;
  PData: PChar;
  SizeBytes: SIZE_T;
  JObj: TJSONObject;
begin
  Action := LowerCase(Args.Positional(0, 'get'));

  if Action = 'get' then
  begin
    if not OpenClipboard(0) then
      Exit(TCommandResult.Fail('Could not open Windows clipboard'));
    try
      HData := GetClipboardData(CF_UNICODETEXT);
      if HData = 0 then
        Text := ''
      else
      begin
        PData := GlobalLock(HData);
        try
          if PData <> nil then
            Text := string(PData)
          else
            Text := '';
        finally
          GlobalUnlock(HData);
        end;
      end;
    finally
      CloseClipboard;
    end;
    JObj := TJSONObject.Create;
    JObj.AddPair('text', Text);
    Exit(TCommandResult.Ok(Text, JObj));
  end
  else if Action = 'set' then
  begin
    if Args.Count >= 2 then
      Text := string.Join(' ', Args.PositionalsFrom(1))
    else if Ctx.HasStdin then
      Text := Ctx.StdinText
    else
      Exit(TCommandResult.Fail('Usage: clip set <text> (or pipe stdin)'));

    if not OpenClipboard(0) then
      Exit(TCommandResult.Fail('Could not open Windows clipboard'));
    try
      EmptyClipboard;
      SizeBytes := (Length(Text) + 1) * SizeOf(Char);
      HData := GlobalAlloc(GMEM_MOVEABLE, SizeBytes);
      if HData = 0 then
        Exit(TCommandResult.Fail('GlobalAlloc failed'));
      PData := GlobalLock(HData);
      if PData = nil then
      begin
        GlobalFree(HData);
        Exit(TCommandResult.Fail('GlobalLock failed'));
      end;
      try
        Move(PChar(Text)^, PData^, SizeBytes);
      finally
        GlobalUnlock(HData);
      end;
      if SetClipboardData(CF_UNICODETEXT, HData) = 0 then
      begin
        GlobalFree(HData);
        Exit(TCommandResult.Fail('SetClipboardData failed'));
      end;
    finally
      CloseClipboard;
    end;
    JObj := TJSONObject.Create;
    JObj.AddPair('length', TJSONNumber.Create(Length(Text)));
    Exit(TCommandResult.Ok(Format('Copied %d characters to clipboard', [Length(Text)]), JObj));
  end;

  Result := TCommandResult.Fail('Usage: clip <get|set> [text]');
end;

function CmdAlias(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  JObj: TJSONObject;
  Rows: TList<TArray<string>>;
begin
  if Args.Count >= 2 then
  begin
    var Name := Args.Positional(0);
    var Expansion := string.Join(' ', Args.PositionalsFrom(1));
    Ctx.Aliases.AddOrSetValue(Name, Expansion);
    Exit(TCommandResult.Ok(Format('alias %s="%s"', [Name, Expansion])));
  end;

  JObj := TJSONObject.Create;
  Rows := TList<TArray<string>>.Create;
  try
    for var Pair in Ctx.Aliases do
    begin
      JObj.AddPair(Pair.Key, Pair.Value);
      Rows.Add([Pair.Key, Pair.Value]);
    end;
    Result := TCommandResult.Ok(
      TConsoleHelper.RenderTable(['ALIAS', 'EXPANSION'], Rows.ToArray, Ctx.NoColor), JObj);
  finally
    Rows.Free;
  end;
end;

function CmdHistory(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  I: Integer;
  JArr: TJSONArray;
  SB: TStringBuilder;
begin
  JArr := TJSONArray.Create;
  SB := TStringBuilder.Create;
  try
    for I := 0 to Ctx.History.Count - 1 do
    begin
      JArr.Add(Ctx.History[I]);
      SB.AppendFormat('%4d  %s' + sLineBreak, [I + 1, Ctx.History[I]]);
    end;
    Result := TCommandResult.Ok(SB.ToString, JArr);
  finally
    SB.Free;
  end;
end;

function CmdSleep(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Ms: Integer;
begin
  Ms := StrToIntDef(Args.Positional(0, '1000'), 1000);
  if Ms > 0 then Sleep(Ms);
  Result := TCommandResult.Ok(Format('Slept %d ms', [Ms]));
end;

function CmdExec(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Exe: string;
  SubArgs: TArray<string>;
  TimeoutMs: Integer;
  ExtRes: TExternalProcResult;
  JObj: TJSONObject;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: exec <program> [args...] [--timeout=120000]'));

  Exe := Args.Positional(0);
  SubArgs := Args.PositionalsFrom(1);
  TimeoutMs := Args.FlagInt('timeout', 't', 120000);

  ExtRes := TShellEngine.RunExternal(Ctx, Exe, SubArgs, Ctx.StdinText, TimeoutMs, False);
  JObj := TJSONObject.Create;
  JObj.AddPair('program', Exe);
  JObj.AddPair('exitCode', TJSONNumber.Create(ExtRes.ExitCode));
  JObj.AddPair('stdout', ExtRes.StdOut);
  JObj.AddPair('stderr', ExtRes.StdErr);
  JObj.AddPair('timedOut', TJSONBool.Create(ExtRes.TimedOut));

  if ExtRes.ErrorMessage <> '' then
    Result := TCommandResult.Fail(ExtRes.ErrorMessage, ExtRes.ExitCode, JObj)
  else if ExtRes.ExitCode <> 0 then
    Result := TCommandResult.Fail(Trim(ExtRes.StdErr + ' ' + ExtRes.StdOut), ExtRes.ExitCode, JObj)
  else
    Result := TCommandResult.Ok(ExtRes.StdOut, JObj);
end;

function CmdRun(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  ScriptPath: string;
  ScriptArgs: TArray<string>;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: run <script.awsh> [args...]'));
  ScriptPath := Args.Positional(0);
  ScriptArgs := Args.PositionalsFrom(1);
  Result := TScriptEngine.RunFile(Ctx, ScriptPath, ScriptArgs, True);
end;

function CmdEval(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Expr, Val: string;
  JObj: TJSONObject;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: eval "<expression>"'));
  Expr := string.Join(' ', Args.PositionalsFrom(0));
  Val := TScriptEngine.EvalExpr(Ctx, Expr);
  JObj := TJSONObject.Create;
  JObj.AddPair('expr', Expr);
  JObj.AddPair('value', Val);
  Result := TCommandResult.Ok(Val, JObj);
end;

function CmdVars(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  JObj: TJSONObject;
  Rows: TList<TArray<string>>;
begin
  JObj := TJSONObject.Create;
  Rows := TList<TArray<string>>.Create;
  try
    for var Pair in Ctx.Vars do
    begin
      JObj.AddPair(Pair.Key, Pair.Value);
      Rows.Add([Pair.Key, Pair.Value]);
    end;
    Result := TCommandResult.Ok(
      TConsoleHelper.RenderTable(['VARIABLE', 'VALUE'], Rows.ToArray, Ctx.NoColor), JObj);
  finally
    Rows.Free;
  end;
end;

procedure RegisterSystemCommands;
var
  Reg: TCommandRegistry;
  M: TCommandMeta;
begin
  Reg := TCommandRegistry.Instance;

  M := Default(TCommandMeta);
  M.Name := 'help'; M.Category := 'shell';
  M.Summary := 'List commands, inspect usage, or export AI tool schema (--json)';
  M.Usage := 'help [command] [--json]';
  Reg.RegisterCommand(M, CmdHelp);

  M := Default(TCommandMeta);
  M.Name := 'version'; M.Category := 'shell';
  M.Summary := 'Show AgentWinCLI version and platform details';
  M.Usage := 'version';
  Reg.RegisterCommand(M, CmdVersion);

  M := Default(TCommandMeta);
  M.Name := 'exit'; M.Aliases := ['quit']; M.Category := 'shell';
  M.Summary := 'Exit interactive shell';
  M.Usage := 'exit';
  Reg.RegisterCommand(M, CmdExit);

  M := Default(TCommandMeta);
  M.Name := 'clear'; M.Category := 'shell';
  M.Summary := 'Clear terminal screen';
  M.Usage := 'clear';
  Reg.RegisterCommand(M, CmdClear);

  M := Default(TCommandMeta);
  M.Name := 'echo'; M.Category := 'shell';
  M.Summary := 'Print text (with $VAR / %VAR% expansion)';
  M.Usage := 'echo <text...>';
  Reg.RegisterCommand(M, CmdEcho);

  M := Default(TCommandMeta);
  M.Name := 'env'; M.Category := 'system';
  M.Summary := 'Inspect, search, set, or unset environment variables';
  M.Usage := 'env [list|get|set|unset|search] [name] [value]';
  Reg.RegisterCommand(M, CmdEnv);

  M := Default(TCommandMeta);
  M.Name := 'path'; M.Category := 'system';
  M.Summary := 'Inspect PATH entries and validate existing directories';
  M.Usage := 'path [--add=<dir>]';
  Reg.RegisterCommand(M, CmdPath);

  M := Default(TCommandMeta);
  M.Name := 'which'; M.Category := 'system';
  M.Summary := 'Locate a built-in command or external executable on PATH';
  M.Usage := 'which <command>';
  Reg.RegisterCommand(M, CmdWhich);

  M := Default(TCommandMeta);
  M.Name := 'ps'; M.Category := 'system';
  M.Summary := 'List running Windows processes with PID, threads, and memory';
  M.Usage := 'ps [filter] [--filter=<name>]';
  Reg.RegisterCommand(M, CmdPs);

  M := Default(TCommandMeta);
  M.Name := 'kill'; M.Category := 'system';
  M.Summary := 'Terminate a Windows process by PID';
  M.Usage := 'kill <pid>';
  M.IsDestructive := True;
  Reg.RegisterCommand(M, CmdKill);

  M := Default(TCommandMeta);
  M.Name := 'sysinfo'; M.Category := 'system';
  M.Summary := 'Show Windows OS, CPU, RAM, uptime, and disk space';
  M.Usage := 'sysinfo';
  Reg.RegisterCommand(M, CmdSysInfo);

  M := Default(TCommandMeta);
  M.Name := 'clip'; M.Category := 'system';
  M.Summary := 'Read or write Windows clipboard text';
  M.Usage := 'clip <get|set> [text]';
  Reg.RegisterCommand(M, CmdClip);

  M := Default(TCommandMeta);
  M.Name := 'alias'; M.Category := 'shell';
  M.Summary := 'List or define shell command aliases';
  M.Usage := 'alias [name] [expansion...]';
  Reg.RegisterCommand(M, CmdAlias);

  M := Default(TCommandMeta);
  M.Name := 'history'; M.Category := 'shell';
  M.Summary := 'Show command history for the current session';
  M.Usage := 'history';
  Reg.RegisterCommand(M, CmdHistory);

  M := Default(TCommandMeta);
  M.Name := 'sleep'; M.Category := 'shell';
  M.Summary := 'Sleep for N milliseconds';
  M.Usage := 'sleep <ms>';
  Reg.RegisterCommand(M, CmdSleep);

  M := Default(TCommandMeta);
  M.Name := 'exec'; M.Category := 'system';
  M.Summary := 'Run any Windows executable directly with captured stdout/stderr';
  M.Usage := 'exec <program> [args...] [--timeout=120000]';
  Reg.RegisterCommand(M, CmdExec);

  M := Default(TCommandMeta);
  M.Name := 'run'; M.Category := 'scripting';
  M.Summary := 'Execute an AgentWinCLI script (.awsh) with variables, loops, conditionals, and functions';
  M.Usage := 'run <script.awsh> [args...]';
  Reg.RegisterCommand(M, CmdRun);

  M := Default(TCommandMeta);
  M.Name := 'eval'; M.Category := 'scripting';
  M.Summary := 'Evaluate a scripting expression (math, string ops, functions, $(cmd))';
  M.Usage := 'eval "<expression>"';
  Reg.RegisterCommand(M, CmdEval);

  M := Default(TCommandMeta);
  M.Name := 'vars'; M.Category := 'scripting';
  M.Summary := 'List all script variables defined in the current session';
  M.Usage := 'vars';
  Reg.RegisterCommand(M, CmdVars);
end;

end.
