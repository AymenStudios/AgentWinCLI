unit uShell;

interface

uses
  System.SysUtils, System.Classes, uTypes, uParser;

type
  TExternalProcResult = record
    ExitCode: Integer;
    StdOut: string;
    StdErr: string;
    TimedOut: Boolean;
    ErrorMessage: string;
  end;

  TShellEngine = class
  private
    class function ExpandAlias(Ctx: TExecContext; const Args: TArray<string>): TArray<string>;
    class function StripGlobalFlags(Ctx: TExecContext; const Args: TArray<string>;
      out LocalFormat: TOutputFormat; out LocalNoColor: Boolean): TArray<string>;
    class function QuoteWinArg(const Arg: string): string;
    class function ResolveExecutable(Ctx: TExecContext; const Name: string): string;
    class function IsPowerShellCommand(Ctx: TExecContext; const Line: string;
      out PsCmd: string): Boolean;
    class function RunPowerShell(Ctx: TExecContext; const PsCmd: string;
      RenderOutput: Boolean): TCommandResult;
  public
    class function RunExternal(Ctx: TExecContext; const ExeName: string;
      const Args: TArray<string>; const StdinData: string = '';
      TimeoutMs: Cardinal = 120000; MergeStderr: Boolean = False;
      PassThroughConsole: Boolean = False): TExternalProcResult;
    class function ExecuteSingle(Ctx: TExecContext; const Cmd: TSimpleCommand;
      const StdinData: string; HasStdin: Boolean; out LocalFormat: TOutputFormat;
      AllowPassThrough: Boolean = False): TCommandResult;
    class function ExecutePipeline(Ctx: TExecContext; const Pipe: TPipeline;
      out EffectiveFormat: TOutputFormat; AllowPassThrough: Boolean = False): TCommandResult;
    class function ExecuteLine(Ctx: TExecContext; const Line: string;
      RenderOutput: Boolean = True): TCommandResult;
    class function ExecuteScript(Ctx: TExecContext; const ScriptPath: string): TCommandResult;
    class procedure RunRepl(Ctx: TExecContext);
  end;

implementation

uses
  Winapi.Windows, System.IOUtils, System.Generics.Collections, System.JSON,
  System.StrUtils, uConsole, uScript;

class function TShellEngine.ExpandAlias(Ctx: TExecContext;
  const Args: TArray<string>): TArray<string>;
var
  Expansion: string;
  AliasPipelines: TArray<TPipeline>;
  NewArgs: TList<string>;
  I: Integer;
begin
  Result := Args;
  if Length(Args) = 0 then
    Exit;
  if not Ctx.Aliases.TryGetValue(Args[0], Expansion) then
    Exit;

  AliasPipelines := TShellParser.ParseLine(Expansion, Ctx);
  if (Length(AliasPipelines) = 0) or (Length(AliasPipelines[0].Stages) = 0) then
    Exit;

  NewArgs := TList<string>.Create;
  try
    NewArgs.AddRange(AliasPipelines[0].Stages[0].Args);
    for I := 1 to High(Args) do
      NewArgs.Add(Args[I]);
    Result := NewArgs.ToArray;
  finally
    NewArgs.Free;
  end;
end;

class function TShellEngine.StripGlobalFlags(Ctx: TExecContext;
  const Args: TArray<string>; out LocalFormat: TOutputFormat;
  out LocalNoColor: Boolean): TArray<string>;
var
  OutList: TList<string>;
  I: Integer;
  Tok: string;
begin
  LocalFormat := Ctx.Format;
  LocalNoColor := Ctx.NoColor;
  OutList := TList<string>.Create;
  try
    I := 0;
    while I < Length(Args) do
    begin
      Tok := Args[I];
      if SameText(Tok, '--json') then
        LocalFormat := ofJson
      else if SameText(Tok, '--ndjson') then
        LocalFormat := ofNdJson
      else if SameText(Tok, '--plain') then
        LocalFormat := ofPlain
      else if SameText(Tok, '--table') then
        LocalFormat := ofTable
      else if SameText(Tok, '--no-color') then
        LocalNoColor := True
      else if Tok.StartsWith('--format=', True) then
        LocalFormat := ParseOutputFormat(Copy(Tok, 10, MaxInt))
      else if SameText(Tok, '--format') and (I + 1 < Length(Args)) then
      begin
        Inc(I);
        LocalFormat := ParseOutputFormat(Args[I]);
      end
      else
        OutList.Add(Tok);
      Inc(I);
    end;
    Result := OutList.ToArray;
  finally
    OutList.Free;
  end;
end;

class function TShellEngine.QuoteWinArg(const Arg: string): string;
var
  I, Backslashes: Integer;
  SB: TStringBuilder;
  NeedsQuote: Boolean;
begin
  if Arg = '' then Exit('""');
  NeedsQuote := False;
  for I := 1 to Length(Arg) do
    if CharInSet(Arg[I], [' ', #9, '"']) then
    begin
      NeedsQuote := True;
      Break;
    end;
  if not NeedsQuote then
    Exit(Arg);

  SB := TStringBuilder.Create;
  try
    SB.Append('"');
    Backslashes := 0;
    for I := 1 to Length(Arg) do
    begin
      if Arg[I] = '\' then
        Inc(Backslashes)
      else if Arg[I] = '"' then
      begin
        if Backslashes > 0 then
          SB.Append(StringOfChar('\', Backslashes * 2));
        Backslashes := 0;
        SB.Append('\"');
      end
      else
      begin
        if Backslashes > 0 then
          SB.Append(StringOfChar('\', Backslashes));
        Backslashes := 0;
        SB.Append(Arg[I]);
      end;
    end;
    if Backslashes > 0 then
      SB.Append(StringOfChar('\', Backslashes * 2));
    SB.Append('"');
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

class function TShellEngine.ResolveExecutable(Ctx: TExecContext; const Name: string): string;
const
  Exts: array[0..3] of string = ('.exe', '.cmd', '.bat', '.com');
var
  Candidate, PathEnv, Dir, Ext: string;
  PathDirs: TArray<string>;
begin
  Result := '';
  if Name = '' then Exit;

  // Direct or relative path
  if (Pos('\', Name) > 0) or (Pos('/', Name) > 0) or (Pos(':', Name) > 0) then
  begin
    Candidate := Ctx.ResolvePath(Name);
    if TFile.Exists(Candidate) then Exit(Candidate);
    for Ext in Exts do
      if TFile.Exists(Candidate + Ext) then
        Exit(Candidate + Ext);
    Exit;
  end;

  // Check current directory first
  Candidate := TPath.Combine(Ctx.Cwd, Name);
  if TFile.Exists(Candidate) then Exit(Candidate);
  for Ext in Exts do
    if TFile.Exists(Candidate + Ext) then
      Exit(Candidate + Ext);

  // Search PATH
  PathEnv := Ctx.GetEnvVar('PATH');
  PathDirs := PathEnv.Split([';']);
  for Dir in PathDirs do
  begin
    if Trim(Dir) = '' then Continue;
    Candidate := TPath.Combine(Trim(Dir), Name);
    if TFile.Exists(Candidate) then Exit(Candidate);
    for Ext in Exts do
      if TFile.Exists(Candidate + Ext) then
        Exit(Candidate + Ext);
  end;
end;

class function TShellEngine.RunExternal(Ctx: TExecContext; const ExeName: string;
  const Args: TArray<string>; const StdinData: string;
  TimeoutMs: Cardinal; MergeStderr: Boolean;
  PassThroughConsole: Boolean): TExternalProcResult;
var
  SA: TSecurityAttributes;
  HOutRead, HOutWrite: THandle;
  HErrRead, HErrWrite: THandle;
  HInRead, HInWrite: THandle;
  SI: TStartupInfo;
  PI: TProcessInformation;
  ResolvedExe, CmdLine, Ext: string;
  SB: TStringBuilder;
  I: Integer;
  ExitCode: DWORD;
  WaitRes: DWORD;

  function DrainPipe(PipeHandle: THandle; MS: TMemoryStream): Boolean;
  var
    Buf: array[0..8191] of Byte;
    Avail, BytesRead: DWORD;
  begin
    Result := False;
    while PeekNamedPipe(PipeHandle, nil, 0, nil, @Avail, nil) and (Avail > 0) do
    begin
      if not ReadFile(PipeHandle, Buf[0], SizeOf(Buf), BytesRead, nil) or (BytesRead = 0) then
        Break;
      MS.WriteBuffer(Buf[0], BytesRead);
      Result := True;
    end;
  end;

begin
  Result := Default(TExternalProcResult);
  Result.ExitCode := -1;

  ResolvedExe := ResolveExecutable(Ctx, ExeName);
  if ResolvedExe = '' then
  begin
    Result.ErrorMessage := Format('Command or executable not found: "%s"', [ExeName]);
    Result.ExitCode := 127;
    Exit;
  end;

  Ext := LowerCase(ExtractFileExt(ResolvedExe));
  SB := TStringBuilder.Create;
  try
    if (Ext = '.bat') or (Ext = '.cmd') then
    begin
      SB.Append('cmd.exe /s /c "');
      SB.Append(QuoteWinArg(ResolvedExe));
      for I := 0 to High(Args) do
      begin
        SB.Append(' ');
        SB.Append(QuoteWinArg(Args[I]));
      end;
      SB.Append('"');
    end
    else
    begin
      SB.Append(QuoteWinArg(ResolvedExe));
      for I := 0 to High(Args) do
      begin
        SB.Append(' ');
        SB.Append(QuoteWinArg(Args[I]));
      end;
    end;
    CmdLine := SB.ToString;
  finally
    SB.Free;
  end;

  UniqueString(CmdLine);

  // Interactive console passthrough (for TTY tools like `gh auth login`, `ssh`, `python`, etc.)
  if PassThroughConsole then
  begin
    ZeroMemory(@SI, SizeOf(SI));
    SI.cb := SizeOf(SI);
    ZeroMemory(@PI, SizeOf(PI));
    if not CreateProcess(nil, PChar(CmdLine), nil, nil, True, 0, nil, PChar(Ctx.Cwd), SI, PI) then
    begin
      Result.ErrorMessage := Format('Failed to launch "%s": %s',
        [ExeName, SysErrorMessage(GetLastError)]);
      Exit;
    end;
    WaitForSingleObject(PI.hProcess, INFINITE);
    if GetExitCodeProcess(PI.hProcess, ExitCode) then
      Result.ExitCode := Integer(ExitCode)
    else
      Result.ExitCode := 1;
    CloseHandle(PI.hProcess);
    CloseHandle(PI.hThread);
    Exit;
  end;

  ZeroMemory(@SA, SizeOf(SA));
  SA.nLength := SizeOf(SA);
  SA.bInheritHandle := True;

  HOutRead := 0; HOutWrite := 0;
  HErrRead := 0; HErrWrite := 0;
  HInRead := 0; HInWrite := 0;

  if not CreatePipe(HOutRead, HOutWrite, @SA, 0) then
  begin
    Result.ErrorMessage := 'Failed to create stdout pipe';
    Exit;
  end;
  SetHandleInformation(HOutRead, HANDLE_FLAG_INHERIT, 0);

  if not CreatePipe(HErrRead, HErrWrite, @SA, 0) then
  begin
    CloseHandle(HOutRead); CloseHandle(HOutWrite);
    Result.ErrorMessage := 'Failed to create stderr pipe';
    Exit;
  end;
  SetHandleInformation(HErrRead, HANDLE_FLAG_INHERIT, 0);

  if not CreatePipe(HInRead, HInWrite, @SA, 0) then
  begin
    CloseHandle(HOutRead); CloseHandle(HOutWrite);
    CloseHandle(HErrRead); CloseHandle(HErrWrite);
    Result.ErrorMessage := 'Failed to create stdin pipe';
    Exit;
  end;
  SetHandleInformation(HInWrite, HANDLE_FLAG_INHERIT, 0);

  var OutMS: TMemoryStream := nil;
  var ErrMS: TMemoryStream := nil;
  ZeroMemory(@PI, SizeOf(PI));
  try
    OutMS := TMemoryStream.Create;
    ErrMS := TMemoryStream.Create;
    ZeroMemory(@SI, SizeOf(SI));
    SI.cb := SizeOf(SI);
    SI.dwFlags := STARTF_USESTDHANDLES or STARTF_USESHOWWINDOW;
    SI.wShowWindow := SW_HIDE;
    SI.hStdInput := HInRead;
    SI.hStdOutput := HOutWrite;
    if MergeStderr then
      SI.hStdError := HOutWrite
    else
      SI.hStdError := HErrWrite;

    if not CreateProcess(nil, PChar(CmdLine), nil, nil, True,
      CREATE_NO_WINDOW, nil, PChar(Ctx.Cwd), SI, PI) then
    begin
      Result.ErrorMessage := Format('Failed to launch "%s": %s',
        [ExeName, SysErrorMessage(GetLastError)]);
      Exit;
    end;

    // Close child-side ends in parent
    CloseHandle(HOutWrite); HOutWrite := 0;
    CloseHandle(HErrWrite); HErrWrite := 0;
    CloseHandle(HInRead);   HInRead := 0;

    // Write stdin asynchronously on a worker thread to prevent >4KB pipe deadlock
    if StdinData <> '' then
    begin
      var InBytes := TEncoding.UTF8.GetBytes(StdinData);
      var WriteHandle := HInWrite;
      HInWrite := 0; // Ownership transferred to writer thread
      TThread.CreateAnonymousThread(
        procedure
        var
          Offset, Total: Integer;
          Written: DWORD;
        begin
          try
            Total := Length(InBytes);
            Offset := 0;
            while Offset < Total do
            begin
              Written := 0;
              if (not WriteFile(WriteHandle, InBytes[Offset], DWORD(Total - Offset), Written, nil)) or (Written = 0) then
                Break;
              Inc(Offset, Integer(Written));
            end;
          finally
            CloseHandle(WriteHandle);
          end;
        end).Start;
    end
    else
    begin
      CloseHandle(HInWrite); HInWrite := 0;
    end;

    // Poll & drain pipes with zero-wait while data is flowing
    var StartTick := GetTickCount64;
    while True do
    begin
      var GotData := DrainPipe(HOutRead, OutMS);
      if DrainPipe(HErrRead, ErrMS) then
        GotData := True;
      if GotData then
        WaitRes := WaitForSingleObject(PI.hProcess, 0)
      else
        WaitRes := WaitForSingleObject(PI.hProcess, 10);
      if WaitRes = WAIT_OBJECT_0 then
        Break;
      if (TimeoutMs > 0) and (GetTickCount64 - StartTick >= TimeoutMs) then
      begin
        TerminateProcess(PI.hProcess, 124);
        Result.TimedOut := True;
        Break;
      end;
    end;

    // Final drain
    DrainPipe(HOutRead, OutMS);
    DrainPipe(HErrRead, ErrMS);

    if GetExitCodeProcess(PI.hProcess, ExitCode) then
      Result.ExitCode := Integer(ExitCode)
    else
      Result.ExitCode := 1;

    if OutMS.Size > 0 then
    begin
      var B: TBytes;
      SetLength(B, OutMS.Size);
      OutMS.Position := 0;
      OutMS.ReadBuffer(B[0], OutMS.Size);
      Result.StdOut := TEncoding.UTF8.GetString(B);
    end;
    if ErrMS.Size > 0 then
    begin
      var B: TBytes;
      SetLength(B, ErrMS.Size);
      ErrMS.Position := 0;
      ErrMS.ReadBuffer(B[0], ErrMS.Size);
      Result.StdErr := TEncoding.UTF8.GetString(B);
    end;
    if Result.TimedOut then
    begin
      Result.ExitCode := 124;
      Result.ErrorMessage := Format('Process timed out after %d ms', [TimeoutMs]);
    end;
  finally
    if PI.hProcess <> 0 then CloseHandle(PI.hProcess);
    if PI.hThread <> 0 then CloseHandle(PI.hThread);
    if HOutRead <> 0 then CloseHandle(HOutRead);
    if HOutWrite <> 0 then CloseHandle(HOutWrite);
    if HErrRead <> 0 then CloseHandle(HErrRead);
    if HErrWrite <> 0 then CloseHandle(HErrWrite);
    if HInRead <> 0 then CloseHandle(HInRead);
    if HInWrite <> 0 then CloseHandle(HInWrite);
    OutMS.Free;
    ErrMS.Free;
  end;
end;

class function TShellEngine.ExecuteSingle(Ctx: TExecContext;
  const Cmd: TSimpleCommand; const StdinData: string; HasStdin: Boolean;
  out LocalFormat: TOutputFormat; AllowPassThrough: Boolean): TCommandResult;
var
  ExpandedArgs, CleanArgs, SubArgs: TArray<string>;
  LocalNoColor: Boolean;
  CmdName: string;
  RegCmd: TRegisteredCommand;
  Parsed: TParsedArgs;
  OldNoColor: Boolean;
  OldFormat: TOutputFormat;
  EffectiveStdin: string;
  EffectiveHasStdin: Boolean;
  ExtRes: TExternalProcResult;
  JObj: TJSONObject;
begin
  LocalFormat := Ctx.Format;
  if Length(Cmd.Args) = 0 then
    Exit(TCommandResult.Ok(''));

  ExpandedArgs := ExpandAlias(Ctx, Cmd.Args);
  CleanArgs := StripGlobalFlags(Ctx, ExpandedArgs, LocalFormat, LocalNoColor);
  if Length(CleanArgs) = 0 then
    Exit(TCommandResult.Ok(''));

  CmdName := CleanArgs[0];
  SetLength(SubArgs, Length(CleanArgs) - 1);
  if Length(SubArgs) > 0 then
    TArray.Copy<string>(CleanArgs, SubArgs, 1, 0, Length(SubArgs));

  // Input redirection
  EffectiveStdin := StdinData;
  EffectiveHasStdin := HasStdin;
  if Cmd.RedirectIn <> '' then
  begin
    var InPath := Ctx.ResolvePath(Cmd.RedirectIn);
    if not TFile.Exists(InPath) then
      Exit(TCommandResult.Fail('Input file not found: ' + InPath));
    EffectiveStdin := TFile.ReadAllText(InPath, TEncoding.UTF8);
    EffectiveHasStdin := True;
  end;

  // Built-in registered command?
  RegCmd := TCommandRegistry.Instance.Find(CmdName);
  if RegCmd <> nil then
  begin
    Parsed := TParsedArgs.Create(SubArgs);
    OldFormat := Ctx.Format;
    OldNoColor := Ctx.NoColor;
    var OldStdinText := Ctx.StdinText;
    var OldHasStdin := Ctx.HasStdin;
    try
      Ctx.Format := LocalFormat;
      Ctx.NoColor := LocalNoColor;
      Ctx.StdinText := EffectiveStdin;
      Ctx.HasStdin := EffectiveHasStdin;

      if Parsed.HasFlag('help', 'h') and not SameText(CmdName, 'help') then
      begin
        var HelpText := Format('%s — %s' + sLineBreak + 'Usage: %s',
          [RegCmd.Meta.Name, RegCmd.Meta.Summary, RegCmd.Meta.Usage]);
        if Length(RegCmd.Meta.Examples) > 0 then
        begin
          HelpText := HelpText + sLineBreak + 'Examples:' + sLineBreak + '  ' +
            string.Join(sLineBreak + '  ', RegCmd.Meta.Examples);
        end;
        Exit(TCommandResult.Ok(HelpText,
          TCommandRegistry.Instance.BuildSchemaJson(RegCmd.Meta.Name)));
      end;

      try
        Result := RegCmd.Handler(Ctx, Parsed);
      except
        on E: Exception do
          Result := TCommandResult.Fail(E.Message);
      end;
    finally
      Ctx.Format := OldFormat;
      Ctx.NoColor := OldNoColor;
      Ctx.StdinText := OldStdinText;
      Ctx.HasStdin := OldHasStdin;
      Parsed.Free;
    end;
    Exit;
  end;

  // External Windows process
  var UsePassThrough := AllowPassThrough and (LocalFormat <> ofJson) and (LocalFormat <> ofNdJson) and
    (not EffectiveHasStdin) and (Cmd.RedirectOut = '') and (Cmd.RedirectIn = '');
  ExtRes := RunExternal(Ctx, CmdName, SubArgs, EffectiveStdin, 120000, Cmd.MergeStderr, UsePassThrough);
  JObj := TJSONObject.Create;
  JObj.AddPair('command', CmdName);
  JObj.AddPair('exitCode', TJSONNumber.Create(ExtRes.ExitCode));
  JObj.AddPair('stdout', ExtRes.StdOut);
  JObj.AddPair('stderr', ExtRes.StdErr);
  JObj.AddPair('timedOut', TJSONBool.Create(ExtRes.TimedOut));

  if ExtRes.ErrorMessage <> '' then
    Result := TCommandResult.Fail(ExtRes.ErrorMessage, ExtRes.ExitCode, JObj)
  else if ExtRes.ExitCode <> 0 then
  begin
    var ErrMsg := Trim(ExtRes.StdErr);
    if ErrMsg = '' then
      ErrMsg := Trim(ExtRes.StdOut);
    if ErrMsg = '' then
      ErrMsg := Format('Process exited with code %d', [ExtRes.ExitCode]);
    Result := TCommandResult.Fail(ErrMsg, ExtRes.ExitCode, JObj);
  end
  else if UsePassThrough then
  begin
    JObj.Free;
    Result := TCommandResult.Ok('', nil);
  end
  else
  begin
    var Combined := ExtRes.StdOut;
    if (ExtRes.StdErr <> '') and not Cmd.MergeStderr then
      Combined := Combined + ExtRes.StdErr;
    Result := TCommandResult.Ok(Combined, JObj);
  end;
end;

class function TShellEngine.ExecutePipeline(Ctx: TExecContext;
  const Pipe: TPipeline; out EffectiveFormat: TOutputFormat;
  AllowPassThrough: Boolean): TCommandResult;
var
  I: Integer;
  StageIn: string;
  HasIn: Boolean;
  StageFmt: TOutputFormat;
  StageRes: TCommandResult;
  StagePass: Boolean;
begin
  Result := TCommandResult.Ok('');
  EffectiveFormat := Ctx.Format;
  StageIn := Ctx.StdinText;
  HasIn := Ctx.HasStdin;

  for I := 0 to High(Pipe.Stages) do
  begin
    StagePass := AllowPassThrough and (Length(Pipe.Stages) = 1) and
      (Pipe.Stages[I].RedirectOut = '') and (Pipe.Stages[I].RedirectIn = '') and not HasIn;
    StageRes := ExecuteSingle(Ctx, Pipe.Stages[I], StageIn, HasIn, StageFmt, StagePass);
    EffectiveFormat := StageFmt;

    // Output redirection on this stage
    if Pipe.Stages[I].RedirectOut <> '' then
    begin
      try
        var OutPath := Ctx.ResolvePath(Pipe.Stages[I].RedirectOut);
        var OutText := TConsoleHelper.RenderResult(StageRes, StageFmt, True, True);
        if Pipe.Stages[I].RedirectAppend then
          TFile.AppendAllText(OutPath, OutText, TEncoding.UTF8)
        else
          TFile.WriteAllText(OutPath, OutText, TEncoding.UTF8);
        StageRes.TextOutput := '';
        StageRes.Message := '';
        StageRes.FreeData;
      except
        StageRes.FreeData;
        raise;
      end;
    end;

    if I < High(Pipe.Stages) then
    begin
      // Feed rendered text into next stage's stdin
      StageIn := TConsoleHelper.RenderResult(StageRes, StageFmt, True, False);
      HasIn := True;
      StageRes.FreeData;
    end
    else
      Result := StageRes;
  end;
end;

class function TShellEngine.IsPowerShellCommand(Ctx: TExecContext;
  const Line: string; out PsCmd: string): Boolean;
const
  PsAliases: array[0..30] of string = (
    'irm', 'iex', 'iwr', 'gci', 'sls', 'gc', 'sc', 'gi', 'gp', 'sp', 'rp',
    'ni', 'ri', 'mi', 'cpi', 'gps', 'spps', 'gsv', 'sasv', 'spsv', 'gm',
    'ft', 'fl', 'ogv', 'gwmi', 'gcim', 'gcm', 'gal', 'gjb', 'rjb', 'sajb'
  );
  PsPipePatterns: array[0..11] of string = (
    '$env:', '$psversiontable', '| foreach-object', '| where-object',
    '| select-object', '| format-table', '| format-list', '| out-',
    '| iex', '| % {', '| ? {', '| convertto-json'
  );
var
  Trimmed, LowerTrim, FirstTok, Pat, A: string;
  I, DashPos: Integer;
  IsVerbNoun: Boolean;
begin
  Result := False;
  PsCmd := '';
  Trimmed := Trim(Line);
  if Trimmed = '' then Exit;

  // Explicit force prefixes: "ps1 <cmd>" or "ps: <cmd>"
  LowerTrim := LowerCase(Trimmed);
  if LowerTrim.StartsWith('ps1 ') then
  begin
    PsCmd := Trim(Copy(Trimmed, 5, MaxInt));
    Exit(PsCmd <> '');
  end;
  if LowerTrim.StartsWith('ps:') then
  begin
    PsCmd := Trim(Copy(Trimmed, 4, MaxInt));
    Exit(PsCmd <> '');
  end;

  // Allow disabling auto-passthrough via `let AWCLI_PS_AUTO = false`
  var AutoFlag := LowerCase(Trim(Ctx.GetVar('AWCLI_PS_AUTO')));
  if (AutoFlag = 'false') or (AutoFlag = '0') or (AutoFlag = 'off') then
    Exit;

  // Unmistakable PowerShell syntax anywhere in the command line
  if Trimmed.StartsWith('& ') or Trimmed.StartsWith('[') then
  begin
    PsCmd := Trimmed;
    Exit(True);
  end;
  for Pat in PsPipePatterns do
    if Pos(Pat, LowerTrim) > 0 then
    begin
      PsCmd := Trimmed;
      Exit(True);
    end;

  // Extract first token
  I := 1;
  while (I <= Length(Trimmed)) and not CharInSet(Trimmed[I], [' ', #9, '|', ';', '(']) do
    Inc(I);
  FirstTok := Copy(Trimmed, 1, I - 1);
  if FirstTok = '' then Exit;

  // Never shadow native awcli commands, user aliases, or real executables on PATH
  if TCommandRegistry.Instance.Find(FirstTok) <> nil then Exit;
  if Ctx.Aliases.ContainsKey(FirstTok) then Exit;
  if ResolveExecutable(Ctx, FirstTok) <> '' then Exit;

  // Known PowerShell aliases (irm, iex, iwr, gci, sls, etc.)
  for A in PsAliases do
    if SameText(FirstTok, A) then
    begin
      PsCmd := Trimmed;
      Exit(True);
    end;

  // PowerShell Verb-Noun cmdlet pattern (e.g., Get-Process, Invoke-WebRequest, Test-NetConnection)
  DashPos := Pos('-', FirstTok);
  if (DashPos > 1) and (DashPos < Length(FirstTok)) then
  begin
    IsVerbNoun := True;
    for I := 1 to DashPos - 1 do
      if not CharInSet(FirstTok[I], ['A'..'Z', 'a'..'z']) then
      begin
        IsVerbNoun := False;
        Break;
      end;
    if IsVerbNoun and not CharInSet(FirstTok[DashPos + 1], ['A'..'Z', 'a'..'z']) then
      IsVerbNoun := False;
    if IsVerbNoun then
      for I := DashPos + 1 to Length(FirstTok) do
        if not CharInSet(FirstTok[I], ['A'..'Z', 'a'..'z', '0'..'9', '-']) then
        begin
          IsVerbNoun := False;
          Break;
        end;
    if IsVerbNoun then
    begin
      PsCmd := Trimmed;
      Exit(True);
    end;
  end;
end;

class function TShellEngine.RunPowerShell(Ctx: TExecContext; const PsCmd: string;
  RenderOutput: Boolean): TCommandResult;
var
  PsExe: string;
  ExtRes: TExternalProcResult;
  UsePassThrough: Boolean;
  JObj: TJSONObject;
begin
  if ResolveExecutable(Ctx, 'pwsh') <> '' then
    PsExe := 'pwsh'
  else
    PsExe := 'powershell';

  UsePassThrough := RenderOutput and Ctx.Interactive and (not Ctx.AgentMode) and
    (not Ctx.Quiet) and (Ctx.Format <> ofJson) and (Ctx.Format <> ofNdJson);

  ExtRes := RunExternal(Ctx, PsExe,
    ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', PsCmd],
    Ctx.StdinText, 120000, False, UsePassThrough);

  Ctx.LastExitCode := ExtRes.ExitCode;

  if ExtRes.ErrorMessage <> '' then
    Result := TCommandResult.Fail(ExtRes.ErrorMessage, ExtRes.ExitCode)
  else if ExtRes.ExitCode <> 0 then
  begin
    var ErrMsg := Trim(ExtRes.StdErr);
    if ErrMsg = '' then ErrMsg := Trim(ExtRes.StdOut);
    if ErrMsg = '' then ErrMsg := Format('PowerShell exited with code %d', [ExtRes.ExitCode]);
    Result := TCommandResult.Fail(ErrMsg, ExtRes.ExitCode);
  end
  else if UsePassThrough then
    Result := TCommandResult.Ok('', nil)
  else
  begin
    JObj := TJSONObject.Create;
    JObj.AddPair('shell', PsExe);
    JObj.AddPair('command', PsCmd);
    JObj.AddPair('exitCode', TJSONNumber.Create(ExtRes.ExitCode));
    JObj.AddPair('stdout', ExtRes.StdOut);
    JObj.AddPair('stderr', ExtRes.StdErr);
    var Combined := ExtRes.StdOut;
    if ExtRes.StdErr <> '' then Combined := Combined + ExtRes.StdErr;
    Result := TCommandResult.Ok(Combined, JObj);
  end;

  if RenderOutput and not Ctx.Quiet then
  begin
    var OutText := TConsoleHelper.RenderResult(Result, Ctx.Format, Ctx.NoColor, True);
    if OutText <> '' then
    begin
      if not Result.Success and (Ctx.Format <> ofJson) and (Ctx.Format <> ofNdJson) then
        TConsoleHelper.WriteErrLn(OutText)
      else if OutText.EndsWith(#10) then
        TConsoleHelper.WriteOut(OutText)
      else
        TConsoleHelper.WriteOutLn(OutText);
    end;
  end;
end;

class function TShellEngine.ExecuteLine(Ctx: TExecContext; const Line: string;
  RenderOutput: Boolean): TCommandResult;
var
  Pipelines: TArray<TPipeline>;
  I: Integer;
  ShouldRun: Boolean;
  PipeRes: TCommandResult;
  OutText: string;
  PsCmd: string;
begin
  Result := TCommandResult.Ok('');
  if Trim(Line) = '' then
    Exit;

  Ctx.History.Add(Line);

  // Seamless PowerShell auto-passthrough for pasted PS cmdlets/pipelines (or explicit `ps1` / `ps:`)
  if IsPowerShellCommand(Ctx, Line, PsCmd) then
    Exit(RunPowerShell(Ctx, PsCmd, RenderOutput));
  Pipelines := TShellParser.ParseLine(Line, Ctx);
  if Length(Pipelines) = 0 then
    Exit;

  for I := 0 to High(Pipelines) do
  begin
    case Pipelines[I].ChainOp of
      coNone, coAlways: ShouldRun := True;
      coAnd: ShouldRun := (Ctx.LastExitCode = 0);
      coOr:  ShouldRun := (Ctx.LastExitCode <> 0);
    else
      ShouldRun := True;
    end;

    if not ShouldRun then
      Continue;

    Result.FreeData;
    var PipeFmt: TOutputFormat;
    var CanPassThrough := RenderOutput and Ctx.Interactive and (not Ctx.AgentMode) and (not Ctx.Quiet);
    PipeRes := ExecutePipeline(Ctx, Pipelines[I], PipeFmt, CanPassThrough);
    Ctx.LastExitCode := PipeRes.ExitCode;
    Result := PipeRes;

    if RenderOutput and not Ctx.Quiet then
    begin
      OutText := TConsoleHelper.RenderResult(Result, PipeFmt, Ctx.NoColor, True);
      if OutText <> '' then
      begin
        if not Result.Success and (PipeFmt <> ofJson) and (PipeFmt <> ofNdJson) then
          TConsoleHelper.WriteErrLn(OutText)
        else
        begin
          if OutText.EndsWith(#10) then
            TConsoleHelper.WriteOut(OutText)
          else
            TConsoleHelper.WriteOutLn(OutText);
        end;
      end;
    end;

    if Ctx.ShouldExit then
      Break;
  end;
end;

class function TShellEngine.ExecuteScript(Ctx: TExecContext;
  const ScriptPath: string): TCommandResult;
begin
  Result := TScriptEngine.RunFile(Ctx, ScriptPath, nil, True);
end;

class procedure TShellEngine.RunRepl(Ctx: TExecContext);
var
  Line: string;
  Prompt: string;
  Res: TCommandResult;
  BlockBuf: TStringList;
  BlockDepth: Integer;
begin
  Ctx.Interactive := True;
  TConsoleHelper.InteractiveShell := True;
  TConsoleHelper.WriteOutLn(
    TConsoleHelper.Colorize(Format('%s v%s', [APP_NAME, APP_VERSION]), ANSI_BOLD + ANSI_CYAN, Ctx.NoColor) +
    ' — Universal Windows Shell, Scripting, DB & AI Agent Platform');
  TConsoleHelper.WriteOutLn(
    TConsoleHelper.Colorize(Format('By %s (%s) | Type "help" for commands or "exit" to quit.',
      [APP_AUTHOR, APP_COMPANY]), ANSI_GRAY, Ctx.NoColor));
  TConsoleHelper.WriteOutLn;

  BlockBuf := TStringList.Create;
  try
    BlockDepth := 0;
    while not Ctx.ShouldExit do
    begin
      TConsoleHelper.ConsumeCtrlC;
      if BlockDepth = 0 then
        Prompt :=
          TConsoleHelper.Colorize('awcli', ANSI_BOLD + ANSI_GREEN, Ctx.NoColor) + ' ' +
          TConsoleHelper.Colorize(Ctx.Cwd, ANSI_CYAN, Ctx.NoColor) +
          TConsoleHelper.Colorize(' > ', ANSI_BOLD + ANSI_YELLOW, Ctx.NoColor)
      else
        Prompt := TConsoleHelper.Colorize('... > ', ANSI_BOLD + ANSI_YELLOW, Ctx.NoColor);
      TConsoleHelper.WriteOut(Prompt);

      var WasCtrlC: Boolean := False;
      if not TConsoleHelper.ReadInteractiveLine(Line, WasCtrlC) then
        Break;
      if WasCtrlC then
      begin
        BlockBuf.Clear;
        BlockDepth := 0;
        TConsoleHelper.WriteOutLn('^C');
        Continue;
      end;
      Line := Trim(Line);
      if (Line = '') and (BlockDepth = 0) then
        Continue;

      if TScriptEngine.IsBlockOpener(Line) then
      begin
        Inc(BlockDepth);
        BlockBuf.Add(Line);
        Continue;
      end;

      if BlockDepth > 0 then
      begin
        BlockBuf.Add(Line);
        if TScriptEngine.IsBlockCloser(Line) then
        begin
          Dec(BlockDepth);
          if BlockDepth = 0 then
          begin
            Res := TScriptEngine.RunSource(Ctx, BlockBuf.Text, nil, True);
            Res.FreeData;
            BlockBuf.Clear;
          end;
        end;
        Continue;
      end;

      Res := TScriptEngine.RunSource(Ctx, Line, nil, True);
      Res.FreeData;
    end;
  finally
    TConsoleHelper.InteractiveShell := False;
    BlockBuf.Free;
  end;
end;

end.
