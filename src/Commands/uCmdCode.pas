unit uCmdCode;

interface

procedure RegisterCodeCommands;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.JSON,
  System.RegularExpressions, System.Generics.Collections, System.StrUtils,
  System.Math, System.NetEncoding, System.IniFiles,
  uTypes, uConsole, uShell;

const
  SKIP_DIRS: array[0..9] of string = (
    '.git', 'node_modules', '__history', '__recovery', 'bin', 'obj',
    '.vs', '__pycache__', '.venv', 'Win32'
  );

  BINARY_EXTS: array[0..14] of string = (
    '.exe', '.dll', '.bpl', '.dcu', '.obj', '.pdb', '.png', '.jpg',
    '.jpeg', '.gif', '.ico', '.zip', '.7z', '.pdf', '.db'
  );

function IsSkippedDir(const Name: string): Boolean;
var
  S: string;
begin
  for S in SKIP_DIRS do
    if SameText(Name, S) then Exit(True);
  Result := False;
end;

function IsBinaryExt(const FileName: string): Boolean;
var
  Ext, S: string;
begin
  Ext := LowerCase(ExtractFileExt(FileName));
  for S in BINARY_EXTS do
    if Ext = S then Exit(True);
  Result := False;
end;

function CmdGrep(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Pattern, Target, ExtFilter: string;
  IgnoreCase: Boolean;
  MaxMatches: Integer;
  RegexOpts: TRegExOptions;
  Regex: TRegEx;
  JArr: TJSONArray;
  SB: TStringBuilder;
  MatchCount: Integer;

  procedure SearchText(const LabelName, Content: string);
  var
    Lines: TArray<string>;
    I: Integer;
    M: TMatch;
    JItem: TJSONObject;
  begin
    Lines := Content.Replace(#13#10, #10).Split([#10]);
    for I := 0 to High(Lines) do
    begin
      if MatchCount >= MaxMatches then Exit;
      M := Regex.Match(Lines[I]);
      if M.Success then
      begin
        Inc(MatchCount);
        JItem := TJSONObject.Create;
        JItem.AddPair('file', LabelName);
        JItem.AddPair('line', TJSONNumber.Create(I + 1));
        JItem.AddPair('column', TJSONNumber.Create(M.Index));
        JItem.AddPair('text', Lines[I]);
        JArr.AddElement(JItem);

        SB.AppendLine(
          TConsoleHelper.Colorize(LabelName, ANSI_CYAN, Ctx.NoColor) + ':' +
          TConsoleHelper.Colorize(IntToStr(I + 1), ANSI_YELLOW, Ctx.NoColor) + ': ' +
          Lines[I]);
      end;
    end;
  end;

  procedure SearchFile(const FilePath: string);
  begin
    if MatchCount >= MaxMatches then Exit;
    if IsBinaryExt(FilePath) then Exit;
    if (ExtFilter <> '') and not SameText(ExtractFileExt(FilePath), ExtFilter) then Exit;
    try
      SearchText(FilePath, TFile.ReadAllText(FilePath, TEncoding.UTF8));
    except
      // Skip unreadable/non-UTF8 files
    end;
  end;

  procedure WalkDir(const Dir: string);
  var
    F, D, Name: string;
  begin
    if MatchCount >= MaxMatches then Exit;
    try
      for F in TDirectory.GetFiles(Dir) do
        SearchFile(F);
      for D in TDirectory.GetDirectories(Dir) do
      begin
        Name := ExtractFileName(D);
        if Name.StartsWith('.') or IsSkippedDir(Name) then Continue;
        WalkDir(D);
      end;
    except
    end;
  end;

begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: grep <regex> [path] [-i] [--ext=.pas] [--max=200]'));

  Pattern := Args.Positional(0);
  IgnoreCase := Args.HasFlag('ignore-case', 'i');
  ExtFilter := Args.FlagValue('ext', '', '');
  if (ExtFilter <> '') and not ExtFilter.StartsWith('.') then
    ExtFilter := '.' + ExtFilter;
  MaxMatches := Max(1, Args.FlagInt('max', 'm', 200));

  RegexOpts := [roCompiled];
  if IgnoreCase then
    Include(RegexOpts, roIgnoreCase);

  try
    Regex := TRegEx.Create(Pattern, RegexOpts);
  except
    on E: Exception do
      Exit(TCommandResult.Fail('Invalid regex: ' + E.Message));
  end;

  MatchCount := 0;
  JArr := TJSONArray.Create;
  SB := TStringBuilder.Create;
  try
    if (Args.Count = 1) and Ctx.HasStdin then
      SearchText('<stdin>', Ctx.StdinText)
    else
    begin
      Target := Ctx.ResolvePath(Args.Positional(1, '.'));
      if TFile.Exists(Target) then
        SearchFile(Target)
      else if TDirectory.Exists(Target) then
        WalkDir(Target)
      else
      begin
        JArr.Free;
        Exit(TCommandResult.Fail('Path not found: ' + Target));
      end;
    end;

    Result := TCommandResult.Ok(SB.ToString, JArr);
  finally
    SB.Free;
  end;
end;

function CmdReplace(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Pattern, Replacement, Target, ExtFilter: string;
  DryRun, IgnoreCase: Boolean;
  RegexOpts: TRegExOptions;
  Regex: TRegEx;
  FilesChanged, TotalRepl: Integer;
  JArr: TJSONArray;
  SB: TStringBuilder;

  procedure ProcessFile(const FilePath: string);
  var
    Text, Updated: string;
    Matches: TMatchCollection;
    JObj: TJSONObject;
  begin
    if IsBinaryExt(FilePath) then Exit;
    if (ExtFilter <> '') and not SameText(ExtractFileExt(FilePath), ExtFilter) then Exit;
    try
      Text := TFile.ReadAllText(FilePath, TEncoding.UTF8);
    except
      Exit;
    end;
    Matches := Regex.Matches(Text);
    if Matches.Count = 0 then Exit;

    Updated := Regex.Replace(Text, Replacement);
    if not DryRun then
      TFile.WriteAllText(FilePath, Updated, TEncoding.UTF8);

    Inc(FilesChanged);
    Inc(TotalRepl, Matches.Count);
    JObj := TJSONObject.Create;
    JObj.AddPair('file', FilePath);
    JObj.AddPair('replacements', TJSONNumber.Create(Matches.Count));
    JArr.AddElement(JObj);
    SB.AppendLine(Format('%s: %d replacement(s)%s',
      [FilePath, Matches.Count, IfThen(DryRun, ' [dry-run]', '')]));
  end;

  procedure WalkDir(const Dir: string);
  var
    F, D, Name: string;
  begin
    try
      for F in TDirectory.GetFiles(Dir) do ProcessFile(F);
      for D in TDirectory.GetDirectories(Dir) do
      begin
        Name := ExtractFileName(D);
        if Name.StartsWith('.') or IsSkippedDir(Name) then Continue;
        WalkDir(D);
      end;
    except
    end;
  end;

begin
  if Args.Count < 2 then
    Exit(TCommandResult.Fail('Usage: replace <regex> <replacement> [path] [--ext=.pas] [-i] [--dry-run]'));

  Pattern := Args.Positional(0);
  Replacement := Args.Positional(1);
  Target := Ctx.ResolvePath(Args.Positional(2, '.'));
  ExtFilter := Args.FlagValue('ext', '', '');
  if (ExtFilter <> '') and not ExtFilter.StartsWith('.') then
    ExtFilter := '.' + ExtFilter;
  DryRun := Args.HasFlag('dry-run');
  IgnoreCase := Args.HasFlag('ignore-case', 'i');

  RegexOpts := [roCompiled];
  if IgnoreCase then Include(RegexOpts, roIgnoreCase);
  try
    Regex := TRegEx.Create(Pattern, RegexOpts);
  except
    on E: Exception do
      Exit(TCommandResult.Fail('Invalid regex: ' + E.Message));
  end;

  FilesChanged := 0;
  TotalRepl := 0;
  JArr := TJSONArray.Create;
  SB := TStringBuilder.Create;
  try
    if TFile.Exists(Target) then
      ProcessFile(Target)
    else if TDirectory.Exists(Target) then
      WalkDir(Target)
    else
    begin
      JArr.Free;
      Exit(TCommandResult.Fail('Path not found: ' + Target));
    end;

    SB.AppendLine(Format('Total: %d replacement(s) across %d file(s)', [TotalRepl, FilesChanged]));
    var JRoot := TJSONObject.Create;
    JRoot.AddPair('filesChanged', TJSONNumber.Create(FilesChanged));
    JRoot.AddPair('totalReplacements', TJSONNumber.Create(TotalRepl));
    JRoot.AddPair('dryRun', TJSONBool.Create(DryRun));
    JRoot.AddPair('files', JArr);
    Result := TCommandResult.Ok(SB.ToString, JRoot);
  finally
    SB.Free;
  end;
end;

function CmdOutline(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  FilePath, Ext, Pattern: string;
  Lines: TArray<string>;
  Regex: TRegEx;
  I: Integer;
  JArr: TJSONArray;
  SB: TStringBuilder;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: outline <source-file>'));

  FilePath := Ctx.ResolvePath(Args.Positional(0));
  if not TFile.Exists(FilePath) then
    Exit(TCommandResult.Fail('File not found: ' + FilePath));

  Ext := LowerCase(ExtractFileExt(FilePath));
  if (Ext = '.pas') or (Ext = '.dpr') or (Ext = '.dpk') then
    Pattern := '^\s*(unit|program|library|class\s+function|class\s+procedure|function|procedure|constructor|destructor|property|[A-Za-z_]\w*\s*=\s*(class|record|interface|object))\b'
  else if (Ext = '.py') then
    Pattern := '^\s*(class|def|async\s+def)\s+[A-Za-z_]\w*'
  else if (Ext = '.ts') or (Ext = '.tsx') or (Ext = '.js') or (Ext = '.jsx') or (Ext = '.mjs') then
    Pattern := '^\s*(export\s+)?(default\s+)?(async\s+)?(function|class|interface|type|enum|const\s+\w+\s*=\s*(\(|async))'
  else if (Ext = '.cs') or (Ext = '.java') or (Ext = '.kt') then
    Pattern := '^\s*(public|private|protected|internal|static|async|virtual|override|abstract|sealed|data|fun|\s)*(class|interface|struct|record|enum|fun\s+\w+|void|[A-Za-z_]\w*(<[^>]+>)?\s+[A-Za-z_]\w*\s*\()'
  else if (Ext = '.go') then
    Pattern := '^\s*(func|type\s+\w+\s+(struct|interface))\b'
  else if (Ext = '.rs') then
    Pattern := '^\s*(pub(\([^)]*\))?\s+)?(async\s+)?(fn|struct|enum|trait|impl|mod)\b'
  else if (Ext = '.cpp') or (Ext = '.cc') or (Ext = '.c') or (Ext = '.h') or (Ext = '.hpp') then
    Pattern := '^\s*(template\s*<[^>]+>\s*)?(class|struct|enum|namespace|virtual|static|inline|[A-Za-z_]\w*[\*&\s]+[A-Za-z_]\w*(::\w+)?\s*\()'
  else if (Ext = '.php') then
    Pattern := '^\s*(abstract\s+|final\s+)?(class|interface|trait|enum|(public|protected|private|static|\s)*function)\s+[A-Za-z_]\w*'
  else if (Ext = '.rb') then
    Pattern := '^\s*(class|module|def)\s+[A-Za-z_]\w*'
  else if (Ext = '.swift') then
    Pattern := '^\s*(public|private|internal|open|fileprivate|final|\s)*(class|struct|enum|protocol|actor|func)\s+[A-Za-z_]\w*'
  else if (Ext = '.sql') then
    Pattern := '^\s*(CREATE|ALTER)\s+(OR\s+REPLACE\s+)?(TABLE|VIEW|PROCEDURE|FUNCTION|TRIGGER|INDEX)\b'
  else
    Pattern := '^\s*(class|function|procedure|def|func|fn|interface|struct|type|enum|trait|module)\b';

  Regex := TRegEx.Create(Pattern, [roIgnoreCase]);
  Lines := TFile.ReadAllLines(FilePath, TEncoding.UTF8);

  JArr := TJSONArray.Create;
  SB := TStringBuilder.Create;
  try
    for I := 0 to High(Lines) do
    begin
      if Regex.IsMatch(Lines[I]) then
      begin
        var Trimmed := Trim(Lines[I]);
        var JItem := TJSONObject.Create;
        JItem.AddPair('line', TJSONNumber.Create(I + 1));
        JItem.AddPair('signature', Trimmed);
        JArr.AddElement(JItem);
        SB.AppendFormat('%5d | %s' + sLineBreak, [I + 1, Trimmed]);
      end;
    end;
    Result := TCommandResult.Ok(SB.ToString, JArr);
  finally
    SB.Free;
  end;
end;

function CmdWc(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Content, SourceName: string;
  LineCount, WordCount, CharCount, ByteCount: Integer;
  InWord: Boolean;
  C: Char;
  JObj: TJSONObject;
begin
  if Args.Count > 0 then
  begin
    SourceName := Ctx.ResolvePath(Args.Positional(0));
    if not TFile.Exists(SourceName) then
      Exit(TCommandResult.Fail('File not found: ' + SourceName));
    Content := TFile.ReadAllText(SourceName, TEncoding.UTF8);
  end
  else if Ctx.HasStdin then
  begin
    SourceName := '<stdin>';
    Content := Ctx.StdinText;
  end
  else
    Exit(TCommandResult.Fail('Usage: wc <file> (or pipe stdin)'));

  LineCount := 0;
  WordCount := 0;
  InWord := False;
  for C in Content do
  begin
    if C = #10 then Inc(LineCount);
    if CharInSet(C, [' ', #9, #10, #13]) then
      InWord := False
    else if not InWord then
    begin
      InWord := True;
      Inc(WordCount);
    end;
  end;
  if (Content <> '') and (Content[Length(Content)] <> #10) then
    Inc(LineCount);
  CharCount := Length(Content);
  ByteCount := Length(TEncoding.UTF8.GetBytes(Content));

  JObj := TJSONObject.Create;
  JObj.AddPair('source', SourceName);
  JObj.AddPair('lines', TJSONNumber.Create(LineCount));
  JObj.AddPair('words', TJSONNumber.Create(WordCount));
  JObj.AddPair('chars', TJSONNumber.Create(CharCount));
  JObj.AddPair('bytes', TJSONNumber.Create(ByteCount));
  Result := TCommandResult.Ok(
    Format('lines=%d  words=%d  chars=%d  bytes=%d  %s',
      [LineCount, WordCount, CharCount, ByteCount, SourceName]), JObj);
end;

function CmdJson(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Action, InputText, QueryPath: string;
  RootVal, FoundVal: TJSONValue;
  JObj: TJSONObject;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: json <fmt|minify|validate|get|keys> [file] [path]'));

  Action := LowerCase(Args.Positional(0));
  if (Args.Count >= 2) and TFile.Exists(Ctx.ResolvePath(Args.Positional(1))) then
  begin
    InputText := TFile.ReadAllText(Ctx.ResolvePath(Args.Positional(1)), TEncoding.UTF8);
    QueryPath := Args.Positional(2, '');
  end
  else if Ctx.HasStdin then
  begin
    InputText := Ctx.StdinText;
    QueryPath := Args.Positional(1, '');
  end
  else
    Exit(TCommandResult.Fail('Provide a JSON file path or pipe JSON via stdin'));

  RootVal := TJSONObject.ParseJSONValue(InputText);
  if RootVal = nil then
    Exit(TCommandResult.Fail('Invalid JSON input'));

  try
    if Action = 'validate' then
    begin
      JObj := TJSONObject.Create;
      JObj.AddPair('valid', TJSONBool.Create(True));
      Exit(TCommandResult.Ok('Valid JSON', JObj));
    end
    else if Action = 'fmt' then
      Exit(TCommandResult.Ok(RootVal.Format(2), RootVal.Clone as TJSONValue))
    else if Action = 'minify' then
      Exit(TCommandResult.Ok(RootVal.ToJSON, RootVal.Clone as TJSONValue))
    else if Action = 'keys' then
    begin
      if not (RootVal is TJSONObject) then
        Exit(TCommandResult.Fail('Top-level JSON value is not an object'));
      var KeysArr := TJSONArray.Create;
      var SB := TStringBuilder.Create;
      try
        for var Pair in TJSONObject(RootVal) do
        begin
          KeysArr.Add(Pair.JsonString.Value);
          SB.AppendLine(Pair.JsonString.Value);
        end;
        Exit(TCommandResult.Ok(SB.ToString, KeysArr));
      finally
        SB.Free;
      end;
    end
    else if Action = 'get' then
    begin
      if QueryPath = '' then
        Exit(TCommandResult.Fail('Usage: json get [file] <path> (e.g. data.items[0].name)'));
      if not RootVal.TryGetValue<TJSONValue>(QueryPath, FoundVal) then
        Exit(TCommandResult.Fail('Path not found in JSON: ' + QueryPath));
      if FoundVal is TJSONString then
        Exit(TCommandResult.Ok(TJSONString(FoundVal).Value, FoundVal.Clone as TJSONValue))
      else
        Exit(TCommandResult.Ok(FoundVal.Format(2), FoundVal.Clone as TJSONValue));
    end
    else
      Exit(TCommandResult.Fail('Unknown json subcommand: ' + Action));
  finally
    RootVal.Free;
  end;
end;

function CmdProject(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Root: string;
  ExtCounts: TDictionary<string, Integer>;
  ExtBytes: TDictionary<string, Int64>;
  Detected: TList<string>;
  TotalFiles: Integer;
  TotalBytes: Int64;

  procedure Walk(const Dir: string);
  var
    F, D, Name, Ext: string;
    Sz: Int64;
    Cnt: Integer;
  begin
    try
      for F in TDirectory.GetFiles(Dir) do
      begin
        Inc(TotalFiles);
        Sz := TFile.GetSize(F);
        Inc(TotalBytes, Sz);
        Ext := LowerCase(ExtractFileExt(F));
        if Ext = '' then Ext := '(none)';
        ExtCounts.TryGetValue(Ext, Cnt);
        ExtCounts.AddOrSetValue(Ext, Cnt + 1);
        var CurB: Int64 := 0;
        ExtBytes.TryGetValue(Ext, CurB);
        ExtBytes.AddOrSetValue(Ext, CurB + Sz);
      end;
      for D in TDirectory.GetDirectories(Dir) do
      begin
        Name := ExtractFileName(D);
        if Name.StartsWith('.') or IsSkippedDir(Name) then Continue;
        Walk(D);
      end;
    except
    end;
  end;

begin
  Root := Ctx.ResolvePath(Args.Positional(0, '.'));
  if not TDirectory.Exists(Root) then
    Exit(TCommandResult.Fail('Directory not found: ' + Root));

  ExtCounts := TDictionary<string, Integer>.Create;
  ExtBytes := TDictionary<string, Int64>.Create;
  Detected := TList<string>.Create;
  try
    TotalFiles := 0;
    TotalBytes := 0;
    Walk(Root);

    if Length(TDirectory.GetFiles(Root, '*.dproj')) > 0 then Detected.Add('Delphi (.dproj)');
    if Length(TDirectory.GetFiles(Root, '*.dpr')) > 0 then Detected.Add('Delphi (.dpr)');
    if TFile.Exists(TPath.Combine(Root, 'package.json')) then Detected.Add('Node.js / TypeScript');
    if (Length(TDirectory.GetFiles(Root, '*.sln')) > 0) or
       (Length(TDirectory.GetFiles(Root, '*.csproj')) > 0) then Detected.Add('.NET / C#');
    if TFile.Exists(TPath.Combine(Root, 'pyproject.toml')) or
       TFile.Exists(TPath.Combine(Root, 'requirements.txt')) then Detected.Add('Python');
    if TFile.Exists(TPath.Combine(Root, 'Cargo.toml')) then Detected.Add('Rust');
    if TFile.Exists(TPath.Combine(Root, 'go.mod')) then Detected.Add('Go');
    if TDirectory.Exists(TPath.Combine(Root, '.git')) then Detected.Add('Git Repository');

    var JObj := TJSONObject.Create;
    JObj.AddPair('root', Root);
    JObj.AddPair('totalFiles', TJSONNumber.Create(TotalFiles));
    JObj.AddPair('totalBytes', TJSONNumber.Create(TotalBytes));

    var StackArr := TJSONArray.Create;
    for var S in Detected do StackArr.Add(S);
    JObj.AddPair('detected', StackArr);

    var ExtObj := TJSONObject.Create;
    var Rows: TArray<TArray<string>>;
    SetLength(Rows, ExtCounts.Count);
    var Idx := 0;
    for var Pair in ExtCounts do
    begin
      ExtObj.AddPair(Pair.Key, TJSONNumber.Create(Pair.Value));
      Rows[Idx] := [Pair.Key, IntToStr(Pair.Value), FormatBytes(ExtBytes[Pair.Key])];
      Inc(Idx);
    end;
    JObj.AddPair('extensions', ExtObj);

    var SB := TStringBuilder.Create;
    try
      SB.AppendLine('Workspace: ' + Root);
      SB.AppendLine('Detected:  ' + IfThen(Detected.Count > 0, string.Join(', ', Detected.ToArray), 'Generic'));
      SB.AppendLine(Format('Totals:    %d files (%s)', [TotalFiles, FormatBytes(TotalBytes)]));
      SB.AppendLine;
      SB.Append(TConsoleHelper.RenderTable(['EXT', 'FILES', 'SIZE'], Rows, Ctx.NoColor));
      Result := TCommandResult.Ok(SB.ToString, JObj);
    finally
      SB.Free;
    end;
  finally
    Detected.Free;
    ExtBytes.Free;
    ExtCounts.Free;
  end;
end;

function CmdGit(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  ExtRes: TExternalProcResult;
  JObj: TJSONObject;
begin
  ExtRes := TShellEngine.RunExternal(Ctx, 'git', Args.RawArgs, Ctx.StdinText, 60000, False);
  JObj := TJSONObject.Create;
  JObj.AddPair('exitCode', TJSONNumber.Create(ExtRes.ExitCode));
  JObj.AddPair('stdout', ExtRes.StdOut);
  JObj.AddPair('stderr', ExtRes.StdErr);
  if ExtRes.ErrorMessage <> '' then
    Result := TCommandResult.Fail(ExtRes.ErrorMessage, ExtRes.ExitCode, JObj)
  else if ExtRes.ExitCode <> 0 then
    Result := TCommandResult.Fail(Trim(ExtRes.StdErr + ' ' + ExtRes.StdOut), ExtRes.ExitCode, JObj)
  else
    Result := TCommandResult.Ok(ExtRes.StdOut, JObj);
end;

function CmdBuild(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Root, Config, PlatformName: string;
  Dprojs, Dprs: TArray<string>;
  ExtRes: TExternalProcResult;
  Tool: string;
  ToolArgs: TArray<string>;
  JObj: TJSONObject;
begin
  Root := Ctx.ResolvePath(Args.Positional(0, '.'));
  if not TDirectory.Exists(Root) then
    Exit(TCommandResult.Fail('Directory not found: ' + Root));
  Config := Args.FlagValue('config', 'c', 'Debug');
  PlatformName := Args.FlagValue('platform', 'p', 'Win64');

  Dprojs := TDirectory.GetFiles(Root, '*.dproj');
  Dprs := TDirectory.GetFiles(Root, '*.dpr');

  if Length(Dprojs) > 0 then
  begin
    Tool := 'msbuild';
    ToolArgs := [Dprojs[0], '/t:Build', '/p:Config=' + Config, '/p:Platform=' + PlatformName, '/v:minimal'];
  end
  else if Length(Dprs) > 0 then
  begin
    Tool := IfThen(SameText(PlatformName, 'Win32'), 'dcc32', 'dcc64');
    ToolArgs := [Dprs[0]];
  end
  else if TFile.Exists(TPath.Combine(Root, 'package.json')) then
  begin
    Tool := 'npm';
    ToolArgs := ['run', 'build'];
  end
  else if (Length(TDirectory.GetFiles(Root, '*.sln')) > 0) or
          (Length(TDirectory.GetFiles(Root, '*.csproj')) > 0) then
  begin
    Tool := 'dotnet';
    ToolArgs := ['build', '-c', Config];
  end
  else if TFile.Exists(TPath.Combine(Root, 'Cargo.toml')) then
  begin
    Tool := 'cargo';
    ToolArgs := ['build'];
  end
  else if TFile.Exists(TPath.Combine(Root, 'go.mod')) then
  begin
    Tool := 'go';
    ToolArgs := ['build', './...'];
  end
  else if TFile.Exists(TPath.Combine(Root, 'pom.xml')) then
  begin
    Tool := 'mvn';
    ToolArgs := ['compile'];
  end
  else if TFile.Exists(TPath.Combine(Root, 'build.gradle')) or
          TFile.Exists(TPath.Combine(Root, 'build.gradle.kts')) then
  begin
    Tool := 'gradlew.bat';
    ToolArgs := ['build'];
  end
  else if TFile.Exists(TPath.Combine(Root, 'CMakeLists.txt')) then
  begin
    Tool := 'cmake';
    ToolArgs := ['--build', 'build'];
  end
  else if TFile.Exists(TPath.Combine(Root, 'pyproject.toml')) then
  begin
    Tool := 'python';
    ToolArgs := ['-m', 'build'];
  end
  else if TFile.Exists(TPath.Combine(Root, 'Makefile')) then
  begin
    Tool := 'make';
    ToolArgs := nil;
  end
  else
    Exit(TCommandResult.Fail('No recognized project file found in ' + Root));

  ExtRes := TShellEngine.RunExternal(Ctx, Tool, ToolArgs, '', 300000, True);
  JObj := TJSONObject.Create;
  JObj.AddPair('tool', Tool);
  JObj.AddPair('exitCode', TJSONNumber.Create(ExtRes.ExitCode));
  JObj.AddPair('output', ExtRes.StdOut);

  if ExtRes.ErrorMessage <> '' then
    Result := TCommandResult.Fail(ExtRes.ErrorMessage, ExtRes.ExitCode, JObj)
  else if ExtRes.ExitCode <> 0 then
    Result := TCommandResult.Fail('Build failed:' + sLineBreak + ExtRes.StdOut, ExtRes.ExitCode, JObj)
  else
    Result := TCommandResult.Ok(ExtRes.StdOut, JObj);
end;

function CmdTodo(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Root, ExtFilter: string;
  Regex: TRegEx;
  JArr: TJSONArray;
  Rows: TList<TArray<string>>;

  procedure ScanFile(const FilePath: string);
  var
    Lines: TArray<string>;
    I: Integer;
    M: TMatch;
  begin
    if IsBinaryExt(FilePath) then Exit;
    if (ExtFilter <> '') and not SameText(ExtractFileExt(FilePath), ExtFilter) then Exit;
    try
      Lines := TFile.ReadAllLines(FilePath, TEncoding.UTF8);
    except
      Exit;
    end;
    for I := 0 to High(Lines) do
    begin
      M := Regex.Match(Lines[I]);
      if M.Success then
      begin
        var Tag := UpperCase(M.Groups[1].Value);
        var Msg := Trim(M.Groups[2].Value);
        var JItem := TJSONObject.Create;
        JItem.AddPair('tag', Tag);
        JItem.AddPair('file', FilePath);
        JItem.AddPair('line', TJSONNumber.Create(I + 1));
        JItem.AddPair('text', Msg);
        JArr.AddElement(JItem);
        Rows.Add([Tag, ExtractFileName(FilePath) + ':' + IntToStr(I + 1), Msg]);
      end;
    end;
  end;

  procedure Walk(const Dir: string);
  var
    F, D, Name: string;
  begin
    try
      for F in TDirectory.GetFiles(Dir) do ScanFile(F);
      for D in TDirectory.GetDirectories(Dir) do
      begin
        Name := ExtractFileName(D);
        if Name.StartsWith('.') or IsSkippedDir(Name) then Continue;
        Walk(D);
      end;
    except
    end;
  end;

begin
  Root := Ctx.ResolvePath(Args.Positional(0, '.'));
  ExtFilter := Args.FlagValue('ext', '', '');
  if (ExtFilter <> '') and not ExtFilter.StartsWith('.') then
    ExtFilter := '.' + ExtFilter;

  Regex := TRegEx.Create('\b(TODO|FIXME|HACK|BUG|NOTE)\b[:\s-]*(.*)$', [roIgnoreCase]);
  JArr := TJSONArray.Create;
  Rows := TList<TArray<string>>.Create;
  try
    if TFile.Exists(Root) then ScanFile(Root)
    else if TDirectory.Exists(Root) then Walk(Root)
    else
    begin
      JArr.Free;
      Exit(TCommandResult.Fail('Path not found: ' + Root));
    end;

    Result := TCommandResult.Ok(
      TConsoleHelper.RenderTable(['TAG', 'LOCATION', 'MESSAGE'], Rows.ToArray, Ctx.NoColor), JArr);
  finally
    Rows.Free;
  end;
end;

function CmdLoc(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
type
  TExtStats = record
    Files, Total, Code, Blank, Comments: Integer;
  end;
var
  Root: string;
  Stats: TDictionary<string, TExtStats>;

  procedure ScanFile(const FilePath: string);
  var
    Ext: string;
    Lines: TArray<string>;
    L, Trimmed: string;
    S: TExtStats;
  begin
    if IsBinaryExt(FilePath) then Exit;
    Ext := LowerCase(ExtractFileExt(FilePath));
    if Ext = '' then Ext := '(none)';
    try
      Lines := TFile.ReadAllLines(FilePath, TEncoding.UTF8);
    except
      Exit;
    end;
    if not Stats.TryGetValue(Ext, S) then
      S := Default(TExtStats);
    Inc(S.Files);
    for L in Lines do
    begin
      Inc(S.Total);
      Trimmed := Trim(L);
      if Trimmed = '' then
        Inc(S.Blank)
      else if Trimmed.StartsWith('//') or Trimmed.StartsWith('#') or
              Trimmed.StartsWith('--') or Trimmed.StartsWith('/*') or
              (Trimmed.StartsWith('{') and MatchStr(Ext, ['.pas', '.dpr', '.dpk', '.inc'])) then
        Inc(S.Comments)
      else
        Inc(S.Code);
    end;
    Stats.AddOrSetValue(Ext, S);
  end;

  procedure Walk(const Dir: string);
  var
    F, D, Name: string;
  begin
    try
      for F in TDirectory.GetFiles(Dir) do ScanFile(F);
      for D in TDirectory.GetDirectories(Dir) do
      begin
        Name := ExtractFileName(D);
        if Name.StartsWith('.') or IsSkippedDir(Name) then Continue;
        Walk(D);
      end;
    except
    end;
  end;

begin
  Root := Ctx.ResolvePath(Args.Positional(0, '.'));
  if not TDirectory.Exists(Root) then
    Exit(TCommandResult.Fail('Directory not found: ' + Root));

  Stats := TDictionary<string, TExtStats>.Create;
  try
    Walk(Root);
    var JObj := TJSONObject.Create;
    var Rows := TList<TArray<string>>.Create;
    try
      var TotFiles := 0; var TotCode := 0; var TotComments := 0; var TotBlank := 0; var TotLines := 0;
      for var Pair in Stats do
      begin
        var S := Pair.Value;
        Inc(TotFiles, S.Files); Inc(TotCode, S.Code); Inc(TotComments, S.Comments);
        Inc(TotBlank, S.Blank); Inc(TotLines, S.Total);
        var EObj := TJSONObject.Create;
        EObj.AddPair('files', TJSONNumber.Create(S.Files));
        EObj.AddPair('code', TJSONNumber.Create(S.Code));
        EObj.AddPair('comments', TJSONNumber.Create(S.Comments));
        EObj.AddPair('blank', TJSONNumber.Create(S.Blank));
        EObj.AddPair('total', TJSONNumber.Create(S.Total));
        JObj.AddPair(Pair.Key, EObj);
        Rows.Add([Pair.Key, IntToStr(S.Files), IntToStr(S.Code),
          IntToStr(S.Comments), IntToStr(S.Blank), IntToStr(S.Total)]);
      end;
      Rows.Add(['TOTAL', IntToStr(TotFiles), IntToStr(TotCode),
        IntToStr(TotComments), IntToStr(TotBlank), IntToStr(TotLines)]);
      Result := TCommandResult.Ok(
        TConsoleHelper.RenderTable(['EXT', 'FILES', 'CODE', 'COMMENTS', 'BLANK', 'TOTAL'],
          Rows.ToArray, Ctx.NoColor), JObj);
    finally
      Rows.Free;
    end;
  finally
    Stats.Free;
  end;
end;

function CmdEncodeDecode(Ctx: TExecContext; Args: TParsedArgs; IsDecode: Boolean): TCommandResult;
var
  Mode, Input, Output: string;
  Bytes: TBytes;
  I: Integer;
  SB: TStringBuilder;
  JObj: TJSONObject;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: ' + IfThen(IsDecode, 'decode', 'encode') + ' <base64|url|hex> [text] (or pipe stdin)'));

  Mode := LowerCase(Args.Positional(0));
  if Args.Count >= 2 then
    Input := string.Join(' ', Args.PositionalsFrom(1))
  else if Ctx.HasStdin then
    Input := Ctx.StdinText
  else
    Exit(TCommandResult.Fail('Provide text argument or pipe stdin'));

  if Mode = 'base64' then
  begin
    if IsDecode then Output := TNetEncoding.Base64.Decode(Input)
    else Output := TNetEncoding.Base64.Encode(Input);
  end
  else if Mode = 'url' then
  begin
    if IsDecode then Output := TNetEncoding.URL.Decode(Input)
    else Output := TNetEncoding.URL.Encode(Input);
  end
  else if Mode = 'hex' then
  begin
    if IsDecode then
    begin
      var Clean := StringReplace(Trim(Input), ' ', '', [rfReplaceAll]);
      if Clean = '' then
        Output := ''
      else
      begin
        if (Length(Clean) mod 2) <> 0 then
          Exit(TCommandResult.Fail('Invalid hex string (odd length)'));
        SetLength(Bytes, Length(Clean) div 2);
        if HexToBin(PChar(Clean), @Bytes[0], Length(Bytes)) <> Length(Bytes) then
          Exit(TCommandResult.Fail('Invalid hex character in input'));
        Output := TEncoding.UTF8.GetString(Bytes);
      end;
    end
    else
    begin
      Bytes := TEncoding.UTF8.GetBytes(Input);
      SB := TStringBuilder.Create;
      try
        for I := 0 to High(Bytes) do
          SB.Append(IntToHex(Bytes[I], 2));
        Output := LowerCase(SB.ToString);
      finally
        SB.Free;
      end;
    end;
  end
  else
    Exit(TCommandResult.Fail('Supported modes: base64, url, hex'));

  JObj := TJSONObject.Create;
  JObj.AddPair('mode', Mode);
  JObj.AddPair('result', Output);
  Result := TCommandResult.Ok(Output, JObj);
end;

function CmdUuid(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Count, I: Integer;
  Bare, Upper: Boolean;
  G: TGUID;
  S: string;
  JArr: TJSONArray;
  SB: TStringBuilder;
begin
  Count := Max(1, Args.FlagInt('count', 'n', 1));
  Bare := Args.HasFlag('bare', 'b');
  Upper := Args.HasFlag('upper', 'u');

  JArr := TJSONArray.Create;
  SB := TStringBuilder.Create;
  try
    for I := 1 to Count do
    begin
      G := TGUID.NewGuid;
      S := G.ToString;
      if Bare then
        S := S.Trim(['{', '}']);
      if Upper then S := UpperCase(S) else S := LowerCase(S);
      JArr.Add(S);
      SB.AppendLine(S);
    end;
    Result := TCommandResult.Ok(TrimRight(SB.ToString), JArr);
  finally
    SB.Free;
  end;
end;

function CmdIni(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Action, FilePath, Sec, Key, Val: string;
  Ini: TIniFile;
  List: TStringList;
  JObj: TJSONObject;
  JArr: TJSONArray;
begin
  if Args.Count < 2 then
    Exit(TCommandResult.Fail('Usage: ini <sections|keys|get|set|del> <file.ini> [section] [key] [value]'));

  Action := LowerCase(Args.Positional(0));
  FilePath := Ctx.ResolvePath(Args.Positional(1));
  Ini := TIniFile.Create(FilePath);
  try
    if Action = 'sections' then
    begin
      List := TStringList.Create;
      JArr := TJSONArray.Create;
      try
        Ini.ReadSections(List);
        for var S in List do JArr.Add(S);
        Exit(TCommandResult.Ok(List.Text, JArr));
      finally
        List.Free;
      end;
    end
    else if Action = 'keys' then
    begin
      Sec := Args.Positional(2);
      if Sec = '' then Exit(TCommandResult.Fail('Usage: ini keys <file.ini> <section>'));
      List := TStringList.Create;
      JObj := TJSONObject.Create;
      var SB := TStringBuilder.Create;
      try
        Ini.ReadSection(Sec, List);
        for var K in List do
        begin
          Val := Ini.ReadString(Sec, K, '');
          JObj.AddPair(K, Val);
          SB.AppendLine(K + '=' + Val);
        end;
        Exit(TCommandResult.Ok(SB.ToString, JObj));
      finally
        SB.Free;
        List.Free;
      end;
    end
    else if Action = 'get' then
    begin
      Sec := Args.Positional(2); Key := Args.Positional(3);
      if (Sec = '') or (Key = '') then Exit(TCommandResult.Fail('Usage: ini get <file.ini> <section> <key>'));
      Val := Ini.ReadString(Sec, Key, '');
      JObj := TJSONObject.Create;
      JObj.AddPair('section', Sec); JObj.AddPair('key', Key); JObj.AddPair('value', Val);
      Exit(TCommandResult.Ok(Val, JObj));
    end
    else if Action = 'set' then
    begin
      Sec := Args.Positional(2); Key := Args.Positional(3); Val := Args.Positional(4);
      if (Sec = '') or (Key = '') then Exit(TCommandResult.Fail('Usage: ini set <file.ini> <section> <key> <value>'));
      Ini.WriteString(Sec, Key, Val);
      Exit(TCommandResult.Ok(Format('[%s] %s=%s', [Sec, Key, Val])));
    end
    else if Action = 'del' then
    begin
      Sec := Args.Positional(2); Key := Args.Positional(3, '');
      if Key = '' then Ini.EraseSection(Sec)
      else Ini.DeleteKey(Sec, Key);
      Exit(TCommandResult.Ok('Deleted from ' + FilePath));
    end;
    Result := TCommandResult.Fail('Unknown ini action: ' + Action);
  finally
    Ini.Free;
  end;
end;

function CmdDelphi(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Sub, Root: string;
  JArr: TJSONArray;
  Rows: TList<TArray<string>>;
  SB: TStringBuilder;
begin
  Sub := LowerCase(Args.Positional(0, 'units'));
  Root := Ctx.ResolvePath(Args.Positional(1, '.'));
  if not TDirectory.Exists(Root) then
    Exit(TCommandResult.Fail('Directory not found: ' + Root));

  if Sub = 'units' then
  begin
    var Files := TDirectory.GetFiles(Root, '*.pas', TSearchOption.soAllDirectories);
    JArr := TJSONArray.Create;
    Rows := TList<TArray<string>>.Create;
    try
      for var F in Files do
      begin
        if (Pos('\__history\', F) > 0) or (Pos('\__recovery\', F) > 0) then Continue;
        var Lines := TFile.ReadAllLines(F, TEncoding.UTF8);
        var UnitName := ChangeFileExt(ExtractFileName(F), '');
        var JItem := TJSONObject.Create;
        JItem.AddPair('unit', UnitName);
        JItem.AddPair('path', F);
        JItem.AddPair('lines', TJSONNumber.Create(Length(Lines)));
        JArr.AddElement(JItem);
        Rows.Add([UnitName, IntToStr(Length(Lines)), F]);
      end;
      Exit(TCommandResult.Ok(
        TConsoleHelper.RenderTable(['UNIT', 'LINES', 'PATH'], Rows.ToArray, Ctx.NoColor), JArr));
    finally
      Rows.Free;
    end;
  end
  else if Sub = 'check' then
  begin
    var Dprs := TDirectory.GetFiles(Root, '*.dpr');
    if Length(Dprs) = 0 then
      Exit(TCommandResult.Fail('No .dpr file found in ' + Root));
    var DprText := TFile.ReadAllText(Dprs[0], TEncoding.UTF8);
    var Matches := TRegEx.Matches(DprText, '(\w+)\s+in\s+''([^'']+)''', [roIgnoreCase]);
    JArr := TJSONArray.Create;
    SB := TStringBuilder.Create;
    var Missing := 0;
    try
      SB.AppendLine('Checking DPR: ' + Dprs[0]);
      for var M in Matches do
      begin
        var UName := M.Groups[1].Value;
        var RelPath := M.Groups[2].Value;
        var FullPath := TPath.GetFullPath(TPath.Combine(Root, RelPath));
        var Ok := TFile.Exists(FullPath);
        if not Ok then Inc(Missing);
        var JItem := TJSONObject.Create;
        JItem.AddPair('unit', UName);
        JItem.AddPair('path', RelPath);
        JItem.AddPair('exists', TJSONBool.Create(Ok));
        JArr.AddElement(JItem);
        SB.AppendLine(Format('  [%s] %-22s -> %s', [IfThen(Ok, 'OK', 'MISSING'), UName, RelPath]));
      end;
      if Missing > 0 then
        Exit(TCommandResult.Fail(Format('%d unit(s) missing in %s', [Missing, Dprs[0]]), 1, JArr));
      Exit(TCommandResult.Ok(SB.ToString, JArr));
    finally
      SB.Free;
    end;
  end;

  Result := TCommandResult.Fail('Usage: delphi <units|check> [dir]');
end;

procedure RegisterCodeCommands;
var
  Reg: TCommandRegistry;
  M: TCommandMeta;
begin
  Reg := TCommandRegistry.Instance;

  M := Default(TCommandMeta);
  M.Name := 'grep'; M.Category := 'code';
  M.Summary := 'Recursive regex code search (ripgrep-style, JSON-ready)';
  M.Usage := 'grep <regex> [path] [-i] [--ext=.pas] [--max=200]';
  M.Params := [
    TCommandParamSpec.Create('regex', 'string', 'Regular expression pattern', True),
    TCommandParamSpec.Create('path', 'string', 'File or directory to search', False, '.'),
    TCommandParamSpec.Create('ext', 'string', 'Filter by file extension'),
    TCommandParamSpec.Create('ignore-case', 'boolean', 'Case-insensitive search')
  ];
  Reg.RegisterCommand(M, CmdGrep);

  M := Default(TCommandMeta);
  M.Name := 'replace'; M.Category := 'code';
  M.Summary := 'Multi-file regex search and replace (supports --dry-run)';
  M.Usage := 'replace <regex> <replacement> [path] [--ext=.pas] [-i] [--dry-run]';
  M.IsDestructive := True;
  Reg.RegisterCommand(M, CmdReplace);

  M := Default(TCommandMeta);
  M.Name := 'outline'; M.Category := 'code';
  M.Summary := 'Extract symbols/classes/functions/procedures with line numbers';
  M.Usage := 'outline <file>';
  Reg.RegisterCommand(M, CmdOutline);

  M := Default(TCommandMeta);
  M.Name := 'wc'; M.Category := 'code';
  M.Summary := 'Count lines, words, characters, and bytes';
  M.Usage := 'wc [file]';
  Reg.RegisterCommand(M, CmdWc);

  M := Default(TCommandMeta);
  M.Name := 'json'; M.Category := 'code';
  M.Summary := 'Format, minify, validate, list keys, or query JSON by path';
  M.Usage := 'json <fmt|minify|validate|keys|get> [file] [path]';
  Reg.RegisterCommand(M, CmdJson);

  M := Default(TCommandMeta);
  M.Name := 'project'; M.Category := 'code';
  M.Summary := 'Analyze workspace stack, file counts, and sizes by extension';
  M.Usage := 'project [dir]';
  Reg.RegisterCommand(M, CmdProject);

  M := Default(TCommandMeta);
  M.Name := 'git'; M.Category := 'code';
  M.Summary := 'Run git commands with structured JSON output support';
  M.Usage := 'git <subcommand> [args...]';
  Reg.RegisterCommand(M, CmdGit);

  M := Default(TCommandMeta);
  M.Name := 'build'; M.Category := 'code';
  M.Summary := 'Auto-detect and build Node, .NET, Python, Rust, Go, Java, CMake, Make, or Delphi projects';
  M.Usage := 'build [dir] [--config=Debug|Release] [--platform=Win64|Win32]';
  Reg.RegisterCommand(M, CmdBuild);

  M := Default(TCommandMeta);
  M.Name := 'todo'; M.Category := 'code';
  M.Summary := 'Scan codebase for TODO, FIXME, HACK, BUG, and NOTE annotations';
  M.Usage := 'todo [path] [--ext=.pas]';
  Reg.RegisterCommand(M, CmdTodo);

  M := Default(TCommandMeta);
  M.Name := 'loc'; M.Category := 'code';
  M.Summary := 'Count code, comment, and blank lines grouped by file extension';
  M.Usage := 'loc [dir]';
  Reg.RegisterCommand(M, CmdLoc);

  M := Default(TCommandMeta);
  M.Name := 'encode'; M.Category := 'code';
  M.Summary := 'Encode text to base64, url, or hex';
  M.Usage := 'encode <base64|url|hex> [text]';
  Reg.RegisterCommand(M, function(Ctx: TExecContext; Args: TParsedArgs): TCommandResult
    begin Result := CmdEncodeDecode(Ctx, Args, False); end);

  M := Default(TCommandMeta);
  M.Name := 'decode'; M.Category := 'code';
  M.Summary := 'Decode text from base64, url, or hex';
  M.Usage := 'decode <base64|url|hex> [text]';
  Reg.RegisterCommand(M, function(Ctx: TExecContext; Args: TParsedArgs): TCommandResult
    begin Result := CmdEncodeDecode(Ctx, Args, True); end);

  M := Default(TCommandMeta);
  M.Name := 'uuid'; M.Aliases := ['guid']; M.Category := 'code';
  M.Summary := 'Generate RFC-4122 UUIDs / GUIDs';
  M.Usage := 'uuid [-n 1] [--bare] [--upper]';
  Reg.RegisterCommand(M, CmdUuid);

  M := Default(TCommandMeta);
  M.Name := 'ini'; M.Category := 'code';
  M.Summary := 'Read, write, list sections/keys, or delete entries in .ini files';
  M.Usage := 'ini <sections|keys|get|set|del> <file.ini> [section] [key] [value]';
  Reg.RegisterCommand(M, CmdIni);

  M := Default(TCommandMeta);
  M.Name := 'delphi'; M.Category := 'code';
  M.Summary := 'Delphi developer tools: list project units and verify .dpr references';
  M.Usage := 'delphi <units|check> [dir]';
  Reg.RegisterCommand(M, CmdDelphi);
end;

end.
