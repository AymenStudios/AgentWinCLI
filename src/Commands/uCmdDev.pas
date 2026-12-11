unit uCmdDev;

interface

procedure RegisterDevCommands;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.JSON,
  System.RegularExpressions, System.Generics.Collections, System.StrUtils,
  System.Math, System.DateUtils,
  uTypes, uConsole, uShell;

const
  SKIP_DIRS: array[0..9] of string = (
    '.git', 'node_modules', '__history', '__recovery', 'bin', 'obj',
    '.vs', '__pycache__', '.venv', 'build'
  );

function IsSkipDir(const Name: string): Boolean;
var
  S: string;
begin
  for S in SKIP_DIRS do
    if SameText(Name, S) then Exit(True);
  Result := False;
end;

function Slugify(const S: string): string;
var
  C: Char;
  SB: TStringBuilder;
begin
  SB := TStringBuilder.Create;
  try
    for C in LowerCase(Trim(S)) do
    begin
      if CharInSet(C, ['a'..'z', '0'..'9']) then SB.Append(C)
      else if CharInSet(C, [' ', '_', '-', '/']) then SB.Append('-');
    end;
    Result := Trim(SB.ToString).Trim(['-']);
    if Result = '' then Result := 'untitled';
  finally
    SB.Free;
  end;
end;

{ --- 1. docgen: Automatic Markdown API Documentation Generator --- }

function CmdDocGen(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Target, OutFile: string;
  SB: TStringBuilder;
  JArr: TJSONArray;
  TotalSymbols, TotalFiles: Integer;

  procedure ScanSourceFile(const FilePath: string);
  var
    Ext, Pattern: string;
    Lines: TArray<string>;
    Regex: TRegEx;
    I: Integer;
    DocBuf: TStringList;
    FileSyms: TJSONArray;
    FileHeaderWritten: Boolean;
  begin
    Ext := LowerCase(ExtractFileExt(FilePath));
    if (Ext = '.pas') or (Ext = '.dpr') then
      Pattern := '^\s*(class\s+function|class\s+procedure|function|procedure|constructor|destructor|[A-Za-z_]\w*\s*=\s*(class|record|interface))\b'
    else if (Ext = '.ts') or (Ext = '.tsx') or (Ext = '.js') or (Ext = '.jsx') then
      Pattern := '^\s*(export\s+)?(async\s+)?(function|class|interface|type|enum)\s+[A-Za-z_]\w*'
    else if Ext = '.py' then
      Pattern := '^\s*(class|def|async\s+def)\s+[A-Za-z_]\w*'
    else if (Ext = '.cs') or (Ext = '.java') or (Ext = '.kt') then
      Pattern := '^\s*(public|internal)\s+(static\s+|async\s+|virtual\s+|override\s+)?(class|interface|record|struct|enum|\w+\s+\w+\s*\()'
    else if Ext = '.go' then
      Pattern := '^\s*(func|type\s+\w+\s+(struct|interface))\b'
    else if Ext = '.rs' then
      Pattern := '^\s*(pub(\([^)]*\))?\s+)?(async\s+)?(fn|struct|enum|trait)\b'
    else if (Ext = '.cpp') or (Ext = '.h') or (Ext = '.hpp') then
      Pattern := '^\s*(class|struct|namespace|[A-Za-z_]\w*[\*&\s]+[A-Za-z_]\w*\s*\()'
    else if Ext = '.php' then
      Pattern := '^\s*(class|interface|trait|(public|protected|static|\s)*function)\s+[A-Za-z_]\w*'
    else if Ext = '.rb' then
      Pattern := '^\s*(class|module|def)\s+[A-Za-z_]\w*'
    else
      Exit;

    try
      Lines := TFile.ReadAllLines(FilePath, TEncoding.UTF8);
    except
      Exit;
    end;

    Regex := TRegEx.Create(Pattern, [roIgnoreCase]);
    DocBuf := TStringList.Create;
    FileSyms := TJSONArray.Create;
    FileHeaderWritten := False;
    try
      var InInterface := (Ext <> '.pas'); // For .pas, focus on interface section first
      for I := 0 to High(Lines) do
      begin
        var Trimmed := Trim(Lines[I]);
        if (Ext = '.pas') then
        begin
          if SameText(Trimmed, 'interface') then begin InInterface := True; Continue; end;
          if SameText(Trimmed, 'implementation') then Break;
        end;
        if not InInterface then Continue;

        if Trimmed.StartsWith('///') or Trimmed.StartsWith('//') then
        begin
          DocBuf.Add(Trim(Trimmed.TrimLeft(['/', ' '])));
          Continue;
        end;

        if Regex.IsMatch(Lines[I]) then
        begin
          if not FileHeaderWritten then
          begin
            Inc(TotalFiles);
            SB.AppendLine('## `' + ExtractFileName(FilePath) + '`');
            SB.AppendLine('_Path: `' + FilePath + '`_');
            SB.AppendLine;
            FileHeaderWritten := True;
          end;
          Inc(TotalSymbols);
          SB.AppendLine('- **Line ' + IntToStr(I + 1) + '**: `' + Trimmed + '`');
          var DocStr := Trim(DocBuf.Text);
          if DocStr <> '' then
            SB.AppendLine('  - ' + StringReplace(DocStr, sLineBreak, ' ', [rfReplaceAll]));

          var JSym := TJSONObject.Create;
          JSym.AddPair('line', TJSONNumber.Create(I + 1));
          JSym.AddPair('signature', Trimmed);
          if DocStr <> '' then JSym.AddPair('doc', DocStr);
          FileSyms.AddElement(JSym);
          DocBuf.Clear;
        end
        else if Trimmed <> '' then
          DocBuf.Clear;
      end;

      if FileHeaderWritten then
      begin
        SB.AppendLine;
        var JFile := TJSONObject.Create;
        JFile.AddPair('file', FilePath);
        JFile.AddPair('symbols', FileSyms);
        JArr.AddElement(JFile);
      end
      else
        FileSyms.Free;
    finally
      DocBuf.Free;
    end;
  end;

  procedure Walk(const Dir: string);
  var
    F, D, Name: string;
  begin
    try
      for F in TDirectory.GetFiles(Dir) do ScanSourceFile(F);
      for D in TDirectory.GetDirectories(Dir) do
      begin
        Name := ExtractFileName(D);
        if Name.StartsWith('.') or IsSkipDir(Name) then Continue;
        Walk(D);
      end;
    except
    end;
  end;

begin
  Target := Ctx.ResolvePath(Args.Positional(0, '.'));
  OutFile := Args.FlagValue('out', 'o', '');
  TotalSymbols := 0;
  TotalFiles := 0;

  SB := TStringBuilder.Create;
  JArr := TJSONArray.Create;
  try
    SB.AppendLine('# API Documentation');
    SB.AppendLine;
    SB.AppendLine('_Generated by ' + APP_NAME + ' on ' + IsoTimestamp(Now) + '_');
    SB.AppendLine;

    if TFile.Exists(Target) then ScanSourceFile(Target)
    else if TDirectory.Exists(Target) then Walk(Target)
    else
    begin
      JArr.Free;
      Exit(TCommandResult.Fail('Path not found: ' + Target));
    end;

    var Md := SB.ToString;
    if OutFile <> '' then
    begin
      var FullOut := Ctx.ResolvePath(OutFile);
      TFile.WriteAllText(FullOut, Md, TEncoding.UTF8);
      var JObj := TJSONObject.Create;
      JObj.AddPair('out', FullOut);
      JObj.AddPair('files', TJSONNumber.Create(TotalFiles));
      JObj.AddPair('symbols', TJSONNumber.Create(TotalSymbols));
      JObj.AddPair('items', JArr);
      Exit(TCommandResult.Ok(Format('Generated %s (%d symbols across %d files)',
        [FullOut, TotalSymbols, TotalFiles]), JObj));
    end;

    Result := TCommandResult.Ok(Md, JArr);
  finally
    SB.Free;
  end;
end;

{ --- 2. sdd: Spec-Driven Development Toolkit --- }

function CmdSdd(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Action, SpecsDir: string;
begin
  Action := LowerCase(Args.Positional(0, 'list'));
  SpecsDir := Ctx.ResolvePath(Args.FlagValue('dir', 'd', 'specs'));

  if Action = 'init' then
  begin
    TDirectory.CreateDirectory(SpecsDir);
    var IndexPath := TPath.Combine(SpecsDir, 'README.md');
    if not TFile.Exists(IndexPath) then
      TFile.WriteAllText(IndexPath,
        '# Specifications Index' + sLineBreak + sLineBreak +
        'Manage feature specs using `sdd new <feature>` and verify traceability with `sdd check`.' + sLineBreak,
        TEncoding.UTF8);
    var JObj := TJSONObject.Create;
    JObj.AddPair('specsDir', SpecsDir);
    Exit(TCommandResult.Ok('Initialized SDD workspace at ' + SpecsDir, JObj));
  end
  else if Action = 'new' then
  begin
    var Name := Args.Positional(1, '');
    if Name = '' then Exit(TCommandResult.Fail('Usage: sdd new <feature-name> [--title="Feature Title"]'));
    var Slug := Slugify(Name);
    var Title := Args.FlagValue('title', 't', Name);
    TDirectory.CreateDirectory(SpecsDir);
    var SpecPath := TPath.Combine(SpecsDir, Slug + '.spec.md');

    var Template :=
      '# Spec: ' + Title + sLineBreak + sLineBreak +
      '- **ID**: `SPEC-' + UpperCase(Slug) + '`' + sLineBreak +
      '- **Status**: Draft' + sLineBreak +
      '- **Created**: ' + FormatDateTime('yyyy-mm-dd', Now) + sLineBreak + sLineBreak +
      '## 1. Context & Problem' + sLineBreak +
      'Describe why this feature is needed and the constraints.' + sLineBreak + sLineBreak +
      '## 2. Requirements' + sLineBreak +
      '- `REQ-001`: Primary functional requirement.' + sLineBreak +
      '- `REQ-002`: Secondary functional requirement.' + sLineBreak + sLineBreak +
      '## 3. Architecture & Design' + sLineBreak +
      'Units, interfaces, data models, and error handling.' + sLineBreak + sLineBreak +
      '## 4. Acceptance Criteria' + sLineBreak +
      '- [ ] `AC-001`: Given ..., when ..., then ...' + sLineBreak +
      '- [ ] `AC-002`: Edge cases and error paths verified.' + sLineBreak + sLineBreak +
      '## 5. Verification Plan' + sLineBreak +
      'Reference unit tests (`@req REQ-001`) and integration checks.' + sLineBreak;

    TFile.WriteAllText(SpecPath, Template, TEncoding.UTF8);
    var JObj := TJSONObject.Create;
    JObj.AddPair('path', SpecPath);
    JObj.AddPair('slug', Slug);
    Exit(TCommandResult.Ok('Created spec: ' + SpecPath, JObj));
  end
  else if Action = 'list' then
  begin
    if not TDirectory.Exists(SpecsDir) then
      Exit(TCommandResult.Fail('No specs/ directory found. Run "sdd init" first.'));
    var Files := TDirectory.GetFiles(SpecsDir, '*.spec.md');
    var JArr := TJSONArray.Create;
    var Rows: TArray<TArray<string>>;
    SetLength(Rows, Length(Files));
    for var I := 0 to High(Files) do
    begin
      var Content := TFile.ReadAllText(Files[I], TEncoding.UTF8);
      var StatusM := TRegEx.Match(Content, '\*\*Status\*\*:\s*(.+)', [roIgnoreCase]);
      var Status := IfThen(StatusM.Success, Trim(StatusM.Groups[1].Value), 'Unknown');
      var ReqCnt := TRegEx.Matches(Content, '\bREQ-\d+\b').Count;
      var AcCnt := TRegEx.Matches(Content, '\bAC-\d+\b').Count;
      var JItem := TJSONObject.Create;
      JItem.AddPair('file', ExtractFileName(Files[I]));
      JItem.AddPair('status', Status);
      JItem.AddPair('requirements', TJSONNumber.Create(ReqCnt));
      JItem.AddPair('acceptanceCriteria', TJSONNumber.Create(AcCnt));
      JArr.AddElement(JItem);
      Rows[I] := [ExtractFileName(Files[I]), Status, IntToStr(ReqCnt), IntToStr(AcCnt)];
    end;
    Exit(TCommandResult.Ok(
      TConsoleHelper.RenderTable(['SPEC', 'STATUS', 'REQS', 'ACS'], Rows, Ctx.NoColor), JArr));
  end
  else if Action = 'check' then
  begin
    if not TDirectory.Exists(SpecsDir) then
      Exit(TCommandResult.Fail('No specs/ directory found. Run "sdd init" first.'));

    var SpecFiles := TDirectory.GetFiles(SpecsDir, '*.spec.md');
    var ReqMap := TDictionary<string, string>.Create;
    var CoveredMap := TDictionary<string, Integer>.Create;
    try
      for var SF in SpecFiles do
      begin
        var Content := TFile.ReadAllText(SF, TEncoding.UTF8);
        for var M in TRegEx.Matches(Content, '\b(REQ-\d+|AC-\d+)\b') do
          ReqMap.AddOrSetValue(M.Value, ExtractFileName(SF));
      end;

      // Scan workspace source files safely (skipping node_modules, .git, build, etc.)
      var ReqIdRx := TRegEx.Create('\b(REQ-\d+|AC-\d+)\b', [roCompiled]);
      var ScanDirs := TStack<string>.Create;
      try
        ScanDirs.Push(Ctx.Cwd);
        while ScanDirs.Count > 0 do
        begin
          var CurDir := ScanDirs.Pop;
          try
            for var F in TDirectory.GetFiles(CurDir) do
            begin
              var Ext := LowerCase(ExtractFileExt(F));
              if not MatchStr(Ext, ['.pas', '.dpr', '.ts', '.tsx', '.js', '.jsx', '.py', '.cs', '.go', '.rs', '.java', '.kt', '.cpp', '.c', '.h', '.hpp', '.php', '.rb', '.swift']) then Continue;
              try
                var Txt := TFile.ReadAllText(F, TEncoding.UTF8);
                var SeenInFile := TDictionary<string, Boolean>.Create;
                try
                  for var M in ReqIdRx.Matches(Txt) do
                    if ReqMap.ContainsKey(M.Value) and not SeenInFile.ContainsKey(M.Value) then
                    begin
                      SeenInFile.Add(M.Value, True);
                      var Cnt := 0;
                      CoveredMap.TryGetValue(M.Value, Cnt);
                      CoveredMap.AddOrSetValue(M.Value, Cnt + 1);
                    end;
                finally
                  SeenInFile.Free;
                end;
              except
              end;
            end;
            for var SubD in TDirectory.GetDirectories(CurDir) do
            begin
              var DName := ExtractFileName(SubD);
              if DName.StartsWith('.') or IsSkipDir(DName) or SameText(DName, 'specs') then Continue;
              ScanDirs.Push(SubD);
            end;
          except
          end;
        end;
      finally
        ScanDirs.Free;
      end;

      var JArr := TJSONArray.Create;
      var Rows := TList<TArray<string>>.Create;
      try
        for var Pair in ReqMap do
        begin
          var Hits := 0;
          CoveredMap.TryGetValue(Pair.Key, Hits);
          var Status := IfThen(Hits > 0, 'TRACED (' + IntToStr(Hits) + ')', 'UNTRACED');
          var JItem := TJSONObject.Create;
          JItem.AddPair('id', Pair.Key);
          JItem.AddPair('spec', Pair.Value);
          JItem.AddPair('codeRefs', TJSONNumber.Create(Hits));
          JItem.AddPair('traced', TJSONBool.Create(Hits > 0));
          JArr.AddElement(JItem);
          Rows.Add([Pair.Key, Pair.Value, Status]);
        end;
        Exit(TCommandResult.Ok(
          TConsoleHelper.RenderTable(['REQ/AC ID', 'SPEC', 'TRACEABILITY'], Rows.ToArray, Ctx.NoColor), JArr));
      finally
        Rows.Free;
      end;
    finally
      CoveredMap.Free;
      ReqMap.Free;
    end;
  end;

  Result := TCommandResult.Fail('Usage: sdd <init|new|list|check> [name]');
end;

{ --- 3. tdd: Test-Driven Development Toolkit --- }

function DetectProjectLang(const Root, ExplicitLang: string): string;
begin
  if (ExplicitLang <> '') and not SameText(ExplicitLang, 'auto') then
    Exit(LowerCase(ExplicitLang));
  if TFile.Exists(TPath.Combine(Root, 'tsconfig.json')) then Exit('ts');
  if TFile.Exists(TPath.Combine(Root, 'package.json')) then Exit('js');
  if TFile.Exists(TPath.Combine(Root, 'pyproject.toml')) or
     TFile.Exists(TPath.Combine(Root, 'requirements.txt')) then Exit('python');
  if TFile.Exists(TPath.Combine(Root, 'go.mod')) then Exit('go');
  if TFile.Exists(TPath.Combine(Root, 'Cargo.toml')) then Exit('rust');
  if (Length(TDirectory.GetFiles(Root, '*.sln')) > 0) or
     (Length(TDirectory.GetFiles(Root, '*.csproj')) > 0) then Exit('dotnet');
  if (Length(TDirectory.GetFiles(Root, '*.dproj')) > 0) or
     (Length(TDirectory.GetFiles(Root, '*.dpr')) > 0) then Exit('delphi');
  Result := 'generic';
end;

function CmdTdd(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Action, TestsDir, Lang: string;
begin
  Action := LowerCase(Args.Positional(0, 'run'));
  TestsDir := Ctx.ResolvePath(Args.FlagValue('dir', 'd', 'tests'));
  Lang := DetectProjectLang(Ctx.Cwd, Args.FlagValue('lang', 'l', 'auto'));

  if Action = 'init' then
  begin
    TDirectory.CreateDirectory(TestsDir);
    if Lang = 'delphi' then
    begin
      var AssertPath := TPath.Combine(TestsDir, 'uTestAssert.pas');
      var RunnerPath := TPath.Combine(TestsDir, 'TestRunner.dpr');
      if not TFile.Exists(AssertPath) then
        TFile.WriteAllText(AssertPath,
          'unit uTestAssert;' + sLineBreak + 'interface' + sLineBreak +
          'uses System.SysUtils;' + sLineBreak +
          'type TTestProc = reference to procedure;' + sLineBreak +
          'procedure AssertTrue(Cond: Boolean; const Msg: string = '''');' + sLineBreak +
          'procedure AssertEqual(const Expected, Actual: string; const Msg: string = ''''); overload;' + sLineBreak +
          'procedure AssertEqual(Expected, Actual: Integer; const Msg: string = ''''); overload;' + sLineBreak +
          'procedure RunTest(const Name: string; const Proc: TTestProc);' + sLineBreak +
          'function TestSummary: Integer;' + sLineBreak + 'implementation' + sLineBreak +
          'var GPassed: Integer = 0; GFailed: Integer = 0;' + sLineBreak +
          'procedure AssertTrue(Cond: Boolean; const Msg: string); begin if not Cond then raise Exception.Create(''AssertTrue failed: '' + Msg); end;' + sLineBreak +
          'procedure AssertEqual(const Expected, Actual, Msg: string); begin if Expected <> Actual then raise Exception.CreateFmt(''Expected "%s" got "%s" (%s)'', [Expected, Actual, Msg]); end;' + sLineBreak +
          'procedure AssertEqual(Expected, Actual: Integer; const Msg: string); begin if Expected <> Actual then raise Exception.CreateFmt(''Expected %d got %d (%s)'', [Expected, Actual, Msg]); end;' + sLineBreak +
          'procedure RunTest(const Name: string; const Proc: TTestProc); begin try Proc; Inc(GPassed); WriteLn(''[PASS] '' + Name); except on E: Exception do begin Inc(GFailed); WriteLn(''[FAIL] '' + Name + '' -> '' + E.Message); end; end; end;' + sLineBreak +
          'function TestSummary: Integer; begin WriteLn(Format(''Summary: %d passed, %d failed'', [GPassed, GFailed])); if GFailed > 0 then Result := 1 else Result := 0; end;' + sLineBreak +
          'end.' + sLineBreak, TEncoding.UTF8);
      if not TFile.Exists(RunnerPath) then
        TFile.WriteAllText(RunnerPath,
          'program TestRunner;' + sLineBreak + '{$APPTYPE CONSOLE}' + sLineBreak +
          'uses System.SysUtils, uTestAssert in ''uTestAssert.pas'';' + sLineBreak +
          'begin RunTest(''SanityCheck'', procedure begin AssertEqual(4, 2 + 2); end); ExitCode := TestSummary; end.' + sLineBreak, TEncoding.UTF8);
    end
    else if Lang = 'python' then
      TFile.WriteAllText(TPath.Combine(TestsDir, 'test_sanity.py'),
        'def test_sanity():' + sLineBreak + '    assert 2 + 2 == 4' + sLineBreak, TEncoding.UTF8)
    else if (Lang = 'ts') or (Lang = 'js') then
      TFile.WriteAllText(TPath.Combine(TestsDir, 'sanity.test.' + Lang),
        'import assert from "node:assert/strict";' + sLineBreak +
        'import { test } from "node:test";' + sLineBreak +
        'test("sanity", () => { assert.equal(2 + 2, 4); });' + sLineBreak, TEncoding.UTF8)
    else if Lang = 'go' then
      TFile.WriteAllText(TPath.Combine(Ctx.Cwd, 'sanity_test.go'),
        'package main' + sLineBreak + 'import "testing"' + sLineBreak +
        'func TestSanity(t *testing.T) { if 2+2 != 4 { t.Fatal("math broken") } }' + sLineBreak, TEncoding.UTF8)
    else
      TFile.WriteAllText(TPath.Combine(TestsDir, 'test_sanity.awsh'),
        '# Language-agnostic AgentWinCLI TDD test' + sLineBreak +
        'assert 2 + 2 == 4 -- Sanity check failed' + sLineBreak +
        'echo "[PASS] sanity"' + sLineBreak, TEncoding.UTF8);

    var JObj := TJSONObject.Create;
    JObj.AddPair('testsDir', TestsDir);
    JObj.AddPair('language', Lang);
    Exit(TCommandResult.Ok(Format('Initialized %s TDD harness in %s', [Lang, TestsDir]), JObj));
  end
  else if Action = 'new' then
  begin
    var Name := Args.Positional(1, '');
    if Name = '' then Exit(TCommandResult.Fail('Usage: tdd new <FeatureName> [--lang=auto|ts|js|python|go|rust|dotnet|delphi|awsh]'));
    TDirectory.CreateDirectory(TestsDir);
    var FilePath := '';
    var Code := '';

    if Lang = 'python' then
    begin
      FilePath := TPath.Combine(TestsDir, 'test_' + Slugify(Name) + '.py');
      Code := '# @req REQ-001' + sLineBreak + 'def test_' + Slugify(Name).Replace('-', '_') + '():' + sLineBreak +
              '    assert False, "TDD Red phase: implement test first"' + sLineBreak;
    end
    else if (Lang = 'ts') or (Lang = 'js') then
    begin
      FilePath := TPath.Combine(TestsDir, Slugify(Name) + '.test.' + Lang);
      Code := '// @req REQ-001' + sLineBreak + 'import assert from "node:assert/strict";' + sLineBreak +
              'import { test } from "node:test";' + sLineBreak +
              'test("' + Name + '", () => { assert.fail("TDD Red phase"); });' + sLineBreak;
    end
    else if Lang = 'go' then
    begin
      FilePath := TPath.Combine(Ctx.Cwd, Slugify(Name).Replace('-', '_') + '_test.go');
      Code := '// @req REQ-001' + sLineBreak + 'package main' + sLineBreak + 'import "testing"' + sLineBreak +
              'func Test' + Name + '(t *testing.T) { t.Fatal("TDD Red phase") }' + sLineBreak;
    end
    else if Lang = 'delphi' then
    begin
      var UnitName := 'uTest' + Name;
      FilePath := TPath.Combine(TestsDir, UnitName + '.pas');
      Code := 'unit ' + UnitName + ';' + sLineBreak + 'interface' + sLineBreak +
              'procedure Run' + Name + 'Tests;' + sLineBreak + 'implementation' + sLineBreak +
              'uses uTestAssert;' + sLineBreak +
              'procedure Run' + Name + 'Tests;' + sLineBreak + 'begin' + sLineBreak +
              '  // @req REQ-001' + sLineBreak +
              '  RunTest(''' + Name + ''', procedure begin AssertTrue(False, ''TDD Red phase''); end);' + sLineBreak +
              'end;' + sLineBreak + 'end.' + sLineBreak;
    end
    else
    begin
      FilePath := TPath.Combine(TestsDir, 'test_' + Slugify(Name) + '.awsh');
      Code := '# @req REQ-001' + sLineBreak + 'assert false -- TDD Red phase for ' + Name + sLineBreak;
    end;

    TFile.WriteAllText(FilePath, Code, TEncoding.UTF8);
    var JObj := TJSONObject.Create;
    JObj.AddPair('path', FilePath);
    JObj.AddPair('language', Lang);
    Exit(TCommandResult.Ok('Created ' + Lang + ' TDD test: ' + FilePath, JObj));
  end
  else if Action = 'run' then
  begin
    var Root := Ctx.Cwd;
    var Tool := '';
    var ToolArgs: TArray<string> := nil;

    var ExeRunner := TPath.Combine(TestsDir, 'TestRunner.exe');
    if TFile.Exists(ExeRunner) then
      Tool := ExeRunner
    else if TFile.Exists(TPath.Combine(Root, 'package.json')) then
    begin Tool := 'npm'; ToolArgs := ['test']; end
    else if (Length(TDirectory.GetFiles(Root, '*.sln')) > 0) or
            (Length(TDirectory.GetFiles(Root, '*.csproj')) > 0) then
    begin Tool := 'dotnet'; ToolArgs := ['test']; end
    else if TFile.Exists(TPath.Combine(Root, 'pyproject.toml')) or
            TFile.Exists(TPath.Combine(Root, 'pytest.ini')) then
    begin Tool := 'pytest'; ToolArgs := ['-q']; end
    else if TFile.Exists(TPath.Combine(Root, 'go.mod')) then
    begin Tool := 'go'; ToolArgs := ['test', './...']; end
    else if TFile.Exists(TPath.Combine(Root, 'Cargo.toml')) then
    begin Tool := 'cargo'; ToolArgs := ['test']; end
    else
      Exit(TCommandResult.Fail('No compiled TestRunner.exe or recognized test framework found. Run "tdd init" first.'));

    var ExtRes := TShellEngine.RunExternal(Ctx, Tool, ToolArgs, '', 300000, True);
    var JObj := TJSONObject.Create;
    JObj.AddPair('runner', Tool);
    JObj.AddPair('exitCode', TJSONNumber.Create(ExtRes.ExitCode));
    JObj.AddPair('passed', TJSONBool.Create(ExtRes.ExitCode = 0));
    JObj.AddPair('output', ExtRes.StdOut);
    if ExtRes.ExitCode <> 0 then
      Exit(TCommandResult.Fail(ExtRes.StdOut, ExtRes.ExitCode, JObj))
    else
      Exit(TCommandResult.Ok(ExtRes.StdOut, JObj));
  end;

  Result := TCommandResult.Fail('Usage: tdd <init|new|run> [name]');
end;

{ --- 4. adr: Architecture Decision Records --- }

function CmdAdr(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Action, AdrDir: string;
begin
  Action := LowerCase(Args.Positional(0, 'list'));
  AdrDir := Ctx.ResolvePath(Args.FlagValue('dir', 'd', 'docs\adr'));

  if Action = 'new' then
  begin
    var Title := string.Join(' ', Args.PositionalsFrom(1));
    if Title = '' then Exit(TCommandResult.Fail('Usage: adr new <Decision Title>'));
    TDirectory.CreateDirectory(AdrDir);
    var Existing := TDirectory.GetFiles(AdrDir, '*.md');
    var NextNum := Length(Existing) + 1;
    var FileName := Format('%.4d-%s.md', [NextNum, Slugify(Title)]);
    var FullPath := TPath.Combine(AdrDir, FileName);
    var Content :=
      Format('# ADR-%.4d: %s', [NextNum, Title]) + sLineBreak + sLineBreak +
      '- **Status**: Proposed' + sLineBreak +
      '- **Date**: ' + FormatDateTime('yyyy-mm-dd', Now) + sLineBreak + sLineBreak +
      '## Context' + sLineBreak + 'What is the issue motivating this decision?' + sLineBreak + sLineBreak +
      '## Decision' + sLineBreak + 'What is the change being proposed or made?' + sLineBreak + sLineBreak +
      '## Consequences' + sLineBreak + 'What becomes easier or harder as a result?' + sLineBreak;
    TFile.WriteAllText(FullPath, Content, TEncoding.UTF8);
    var JObj := TJSONObject.Create;
    JObj.AddPair('number', TJSONNumber.Create(NextNum));
    JObj.AddPair('path', FullPath);
    Exit(TCommandResult.Ok('Created ' + FullPath, JObj));
  end
  else if Action = 'list' then
  begin
    if not TDirectory.Exists(AdrDir) then
      Exit(TCommandResult.Ok('No ADRs found in ' + AdrDir, TJSONArray.Create));
    var Files := TDirectory.GetFiles(AdrDir, '*.md');
    TArray.Sort<string>(Files);
    var JArr := TJSONArray.Create;
    var SB := TStringBuilder.Create;
    try
      for var F in Files do
      begin
        JArr.Add(ExtractFileName(F));
        SB.AppendLine(ExtractFileName(F));
      end;
      Exit(TCommandResult.Ok(SB.ToString, JArr));
    finally
      SB.Free;
    end;
  end;

  Result := TCommandResult.Fail('Usage: adr <new|list> [title]');
end;

{ --- 5. changelog: Conventional Commit Changelog Generator --- }

function CmdChangelog(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Range, OutFile: string;
  GitArgs: TArray<string>;
  ExtRes: TExternalProcResult;
  Feats, Fixes, Refactors, Docs, Others: TStringList;
begin
  Range := Args.Positional(0, '');
  OutFile := Args.FlagValue('out', 'o', '');
  if Range <> '' then
    GitArgs := ['log', Range, '--pretty=format:%h|%s']
  else
    GitArgs := ['log', '-n', '50', '--pretty=format:%h|%s'];

  ExtRes := TShellEngine.RunExternal(Ctx, 'git', GitArgs, '', 30000, True);
  if ExtRes.ExitCode <> 0 then
    Exit(TCommandResult.Fail('git log failed: ' + Trim(ExtRes.StdOut + ' ' + ExtRes.ErrorMessage)));

  Feats := TStringList.Create;
  Fixes := TStringList.Create;
  Refactors := TStringList.Create;
  Docs := TStringList.Create;
  Others := TStringList.Create;
  var SB := TStringBuilder.Create;
  try
    for var Line in ExtRes.StdOut.Replace(#13#10, #10).Split([#10], TStringSplitOptions.ExcludeEmpty) do
    begin
      var Bar := Pos('|', Line);
      if Bar <= 1 then Continue;
      var Hash := Copy(Line, 1, Bar - 1);
      var Subj := Trim(Copy(Line, Bar + 1, MaxInt));
      var Low := LowerCase(Subj);
      var Entry := Format('- %s (`%s`)', [Subj, Hash]);
      if Low.StartsWith('feat') then Feats.Add(Entry)
      else if Low.StartsWith('fix') then Fixes.Add(Entry)
      else if Low.StartsWith('refactor') then Refactors.Add(Entry)
      else if Low.StartsWith('docs') then Docs.Add(Entry)
      else Others.Add(Entry);
    end;

    SB.AppendLine('# Changelog');
    SB.AppendLine;
    SB.AppendLine('## ' + FormatDateTime('yyyy-mm-dd', Now));
    SB.AppendLine;
    if Feats.Count > 0 then begin SB.AppendLine('### Features'); SB.AppendLine(Feats.Text); end;
    if Fixes.Count > 0 then begin SB.AppendLine('### Fixes'); SB.AppendLine(Fixes.Text); end;
    if Refactors.Count > 0 then begin SB.AppendLine('### Refactors'); SB.AppendLine(Refactors.Text); end;
    if Docs.Count > 0 then begin SB.AppendLine('### Documentation'); SB.AppendLine(Docs.Text); end;
    if Others.Count > 0 then begin SB.AppendLine('### Other'); SB.AppendLine(Others.Text); end;

    var Md := SB.ToString;
    if OutFile <> '' then
    begin
      var FullOut := Ctx.ResolvePath(OutFile);
      TFile.WriteAllText(FullOut, Md, TEncoding.UTF8);
      Exit(TCommandResult.Ok('Wrote changelog to ' + FullOut));
    end;
    Result := TCommandResult.Ok(Md);
  finally
    SB.Free;
    Others.Free; Docs.Free; Refactors.Free; Fixes.Free; Feats.Free;
  end;
end;

{ --- 6. audit: Static Security & Code Quality Audit --- }

function CmdAudit(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Root: string;
  SecretRx, TodoRx: TRegEx;
  JArr: TJSONArray;
  Rows: TList<TArray<string>>;

  procedure AddFinding(const Sev, Rule, Loc, Detail: string);
  var
    J: TJSONObject;
  begin
    J := TJSONObject.Create;
    J.AddPair('severity', Sev);
    J.AddPair('rule', Rule);
    J.AddPair('location', Loc);
    J.AddPair('detail', Detail);
    JArr.AddElement(J);
    Rows.Add([Sev, Rule, Loc, Detail]);
  end;

  procedure ScanFile(const FilePath: string);
  var
    Ext: string;
    Lines: TArray<string>;
    I: Integer;
  begin
    Ext := LowerCase(ExtractFileExt(FilePath));
    if not MatchStr(Ext, ['.pas', '.dpr', '.ts', '.tsx', '.js', '.jsx', '.py', '.cs', '.go', '.rs', '.java', '.kt', '.cpp', '.c', '.h', '.hpp', '.php', '.rb', '.swift', '.env', '.json', '.ini', '.yaml', '.yml', '.toml']) then
      Exit;
    try
      Lines := TFile.ReadAllLines(FilePath, TEncoding.UTF8);
    except
      Exit;
    end;

    var ShortName := ExtractFileName(FilePath);
    if Length(Lines) > 1000 then
      AddFinding('LOW', 'large-file', ShortName, Format('%d lines (consider splitting)', [Length(Lines)]));

    var SkipSecret := Pos('uCmdDev', FilePath) > 0;
    var SkipTodo := SkipSecret or (Pos('uCmdCode', FilePath) > 0);
    for I := 0 to High(Lines) do
    begin
      var L := Lines[I];
      if (not SkipSecret) and SecretRx.IsMatch(L) then
        AddFinding('HIGH', 'possible-secret', ShortName + ':' + IntToStr(I + 1), Trim(Copy(L, 1, 80)));
      if (not SkipTodo) and TodoRx.IsMatch(L) then
        AddFinding('LOW', 'todo-marker', ShortName + ':' + IntToStr(I + 1), Trim(Copy(L, 1, 80)));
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
        if Name.StartsWith('.') or IsSkipDir(Name) then Continue;
        Walk(D);
      end;
    except
    end;
  end;

begin
  Root := Ctx.ResolvePath(Args.Positional(0, '.'));
  if not TDirectory.Exists(Root) then
    Exit(TCommandResult.Fail('Directory not found: ' + Root));

  SecretRx := TRegEx.Create('(AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{20,}|sk-[A-Za-z0-9]{20,}|BEGIN (RSA |EC )?PRIVATE KEY)', [roCompiled]);
  TodoRx := TRegEx.Create('\b(FIXME|HACK|BUG)\b', [roIgnoreCase, roCompiled]);
  JArr := TJSONArray.Create;
  Rows := TList<TArray<string>>.Create;
  try
    Walk(Root);
    if Rows.Count = 0 then
      Exit(TCommandResult.Ok('Audit clean: 0 findings in ' + Root, JArr));
    Result := TCommandResult.Ok(
      TConsoleHelper.RenderTable(['SEVERITY', 'RULE', 'LOCATION', 'DETAIL'], Rows.ToArray, Ctx.NoColor), JArr);
  finally
    Rows.Free;
  end;
end;

procedure RegisterDevCommands;
var
  Reg: TCommandRegistry;
  M: TCommandMeta;
begin
  Reg := TCommandRegistry.Instance;

  M := Default(TCommandMeta);
  M.Name := 'docgen'; M.Category := 'dev-se';
  M.Summary := 'Generate Markdown API documentation from source code comments & declarations';
  M.Usage := 'docgen [path] [--out=API.md]';
  Reg.RegisterCommand(M, CmdDocGen);

  M := Default(TCommandMeta);
  M.Name := 'sdd'; M.Category := 'dev-se';
  M.Summary := 'Spec-Driven Development toolkit: init, new spec, list, and requirement traceability check';
  M.Usage := 'sdd <init|new|list|check> [name] [--title="..."]';
  Reg.RegisterCommand(M, CmdSdd);

  M := Default(TCommandMeta);
  M.Name := 'tdd'; M.Category := 'dev-se';
  M.Summary := 'Polyglot TDD toolkit: scaffold tests (TS/JS, Python, Go, .NET, Rust, Delphi, .awsh) & run suites';
  M.Usage := 'tdd <init|new|run> [name] [--lang=auto|ts|js|python|go|rust|dotnet|delphi|awsh]';
  Reg.RegisterCommand(M, CmdTdd);

  M := Default(TCommandMeta);
  M.Name := 'adr'; M.Category := 'dev-se';
  M.Summary := 'Architecture Decision Records manager (docs/adr/0001-*.md)';
  M.Usage := 'adr <new|list> [title]';
  Reg.RegisterCommand(M, CmdAdr);

  M := Default(TCommandMeta);
  M.Name := 'changelog'; M.Category := 'dev-se';
  M.Summary := 'Generate grouped Markdown changelog from conventional git commits';
  M.Usage := 'changelog [git-range] [--out=CHANGELOG.md]';
  Reg.RegisterCommand(M, CmdChangelog);

  M := Default(TCommandMeta);
  M.Name := 'audit'; M.Category := 'dev-se';
  M.Summary := 'Static code quality & security audit (secrets, large files, FIXME/HACK/BUG)';
  M.Usage := 'audit [dir]';
  Reg.RegisterCommand(M, CmdAudit);
end;

end.
