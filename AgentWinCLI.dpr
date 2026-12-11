program AgentWinCLI;

{$APPTYPE CONSOLE}

{$R 'AgentWinCLI.res' 'AgentWinCLI.rc'}

uses
  System.SysUtils,
  System.Classes,
  Winapi.ActiveX,
  uTypes in 'src\Core\uTypes.pas',
  uConsole in 'src\Core\uConsole.pas',
  uParser in 'src\Core\uParser.pas',
  uShell in 'src\Core\uShell.pas',
  uScript in 'src\Core\uScript.pas',
  uCmdFilesystem in 'src\Commands\uCmdFilesystem.pas',
  uCmdCode in 'src\Commands\uCmdCode.pas',
  uCmdSystem in 'src\Commands\uCmdSystem.pas',
  uCmdWindows in 'src\Commands\uCmdWindows.pas',
  uCmdDatabase in 'src\Commands\uCmdDatabase.pas',
  uCmdUi in 'src\Commands\uCmdUi.pas',
  uCmdDev in 'src\Commands\uCmdDev.pas',
  uCmdAgent in 'src\Commands\uCmdAgent.pas',
  uCmdRegistry in 'src\Commands\uCmdRegistry.pas',
  uMcpServer in 'src\Agent\uMcpServer.pas';

function QuoteIfNeeded(const S: string): string;
var
  C: Char;
  NeedsQuote: Boolean;
begin
  NeedsQuote := (S = '');
  if not NeedsQuote then
    for C in S do
      if CharInSet(C, [' ', #9, '"', '''', '|', ';', '&', '>', '<', '#', '$', '%', '\']) then
      begin
        NeedsQuote := True;
        Break;
      end;
  if NeedsQuote then
    Result := '''' + StringReplace(S, '''', '''"''"''', [rfReplaceAll]) + ''''
  else
    Result := S;
end;

var
  Ctx: TExecContext;
  I: Integer;
  FirstArg: string;
  Res: TCommandResult;
  SB: TStringBuilder;
  Mcp: TMcpServer;
  ComHr: HRESULT;

begin
  ComHr := CoInitializeEx(nil, COINIT_MULTITHREADED);
  try
  try
    TConsoleHelper.InitConsole;
    RegisterAllCommands;

    Ctx := TExecContext.Create;
    try
      // Mode 1: Interactive Shell REPL (no arguments)
      if ParamCount = 0 then
      begin
        TShellEngine.RunRepl(Ctx);
        ExitCode := Ctx.LastExitCode;
        Exit;
      end;

      FirstArg := ParamStr(1);

      // Mode 2: MCP JSON-RPC stdio server for AI agents (when invoked as `awcli mcp` or `awcli mcp serve`)
      if (SameText(FirstArg, 'mcp') or SameText(FirstArg, '--mcp')) and
         ((ParamCount = 1) or SameText(ParamStr(2), 'serve')) then
      begin
        Mcp := TMcpServer.Create(Ctx);
        try
          Mcp.Run;
        finally
          Mcp.Free;
        end;
        ExitCode := 0;
        Exit;
      end;

      // Capture piped stdin if present
      if TConsoleHelper.IsStdinRedirected then
      begin
        Ctx.StdinText := TConsoleHelper.ReadAllStdin;
        Ctx.HasStdin := True;
      end;

      // Mode 3: Full shell command string (-c "ls | grep pas && echo ok")
      if SameText(FirstArg, '-c') or SameText(FirstArg, '--cmd') then
      begin
        if ParamCount < 2 then
        begin
          TConsoleHelper.WriteErrLn('Usage: awcli -c "<shell command line>"');
          ExitCode := 2;
          Exit;
        end;
        Res := TShellEngine.ExecuteLine(Ctx, ParamStr(2), True);
        try
          ExitCode := Res.ExitCode;
        finally
          Res.FreeData;
        end;
        Exit;
      end;

      // Mode 4: Execute script file (-f script.awsh [args...])
      if SameText(FirstArg, '-f') or SameText(FirstArg, '--file') then
      begin
        if ParamCount < 2 then
        begin
          TConsoleHelper.WriteErrLn('Usage: awcli -f <script.awsh> [args...]');
          ExitCode := 2;
          Exit;
        end;
        var ScriptArgs: TArray<string>;
        if ParamCount > 2 then
        begin
          SetLength(ScriptArgs, ParamCount - 2);
          for I := 3 to ParamCount do
            ScriptArgs[I - 3] := ParamStr(I);
        end;
        Res := TScriptEngine.RunFile(Ctx, ParamStr(2), ScriptArgs, True);
        try
          ExitCode := Res.ExitCode;
        finally
          Res.FreeData;
        end;
        Exit;
      end;

      // Mode 4b: Inline script source (-e "let x = 10\necho $x")
      if SameText(FirstArg, '-e') or SameText(FirstArg, '--eval') then
      begin
        if ParamCount < 2 then
        begin
          TConsoleHelper.WriteErrLn('Usage: awcli -e "<script source>"');
          ExitCode := 2;
          Exit;
        end;
        var Src := StringReplace(ParamStr(2), '\n', sLineBreak, [rfReplaceAll]);
        Res := TScriptEngine.RunSource(Ctx, Src, nil, True);
        try
          ExitCode := Res.ExitCode;
        finally
          Res.FreeData;
        end;
        Exit;
      end;

      // Mode 5: Direct single-shot command invocation (awcli ls src --json)
      SB := TStringBuilder.Create;
      try
        for I := 1 to ParamCount do
        begin
          if I > 1 then SB.Append(' ');
          SB.Append(QuoteIfNeeded(ParamStr(I)));
        end;
        Res := TShellEngine.ExecuteLine(Ctx, SB.ToString, True);
        try
          ExitCode := Res.ExitCode;
        finally
          Res.FreeData;
        end;
      finally
        SB.Free;
      end;
    finally
      Ctx.Free;
    end;
  except
    on E: Exception do
    begin
      TConsoleHelper.WriteErrLn('Fatal: ' + E.ClassName + ': ' + E.Message);
      ExitCode := 1;
    end;
  end;
  finally
    if ComHr >= 0 then
      CoUninitialize;
  end;
end.
