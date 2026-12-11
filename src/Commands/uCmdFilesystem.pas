unit uCmdFilesystem;

interface

procedure RegisterFilesystemCommands;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.JSON,
  System.Generics.Collections, System.Generics.Defaults, System.StrUtils,
  System.Masks, System.Hash, System.DateUtils, System.Math, System.Zip,
  uTypes, uConsole;

const
  SKIP_DIRS: array[0..8] of string = (
    '.git', 'node_modules', '__history', '__recovery', 'bin', 'obj', '.vs', '__pycache__', '.venv'
  );

function IsSkippedDir(const DirName: string): Boolean;
var
  S: string;
begin
  for S in SKIP_DIRS do
    if SameText(DirName, S) then
      Exit(True);
  Result := False;
end;

function CmdPwd(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  J: TJSONObject;
begin
  J := TJSONObject.Create;
  J.AddPair('cwd', Ctx.Cwd);
  Result := TCommandResult.Ok(Ctx.Cwd, J);
end;

function CmdCd(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Target: string;
  J: TJSONObject;
begin
  Target := Args.Positional(0, '~');
  Target := Ctx.ResolvePath(Target);
  if not TDirectory.Exists(Target) then
    Exit(TCommandResult.Fail('Directory not found: ' + Target));

  Ctx.Cwd := Target;
  SetCurrentDir(Target);
  J := TJSONObject.Create;
  J.AddPair('cwd', Ctx.Cwd);
  Result := TCommandResult.Ok(Ctx.Cwd, J);
end;

function CmdLs(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
type
  TEntryInfo = record
    Name: string;
    FullPath: string;
    IsDir: Boolean;
    Size: Int64;
    Modified: TDateTime;
  end;
var
  Target, ExtFilter, SortBy: string;
  ShowAll, Recursive: Boolean;
  Entries: TList<TEntryInfo>;
  SR: TSearchRec;
  Item: TEntryInfo;
  JArr: TJSONArray;
  JObj: TJSONObject;
  Rows: TArray<TArray<string>>;
  I: Integer;

  procedure ScanDir(const DirPath, RelPrefix: string);
  var
    LSR: TSearchRec;
    E: TEntryInfo;
    Full: string;
  begin
    if FindFirst(TPath.Combine(DirPath, '*'), faAnyFile, LSR) = 0 then
    try
      repeat
        if (LSR.Name = '.') or (LSR.Name = '..') then
          Continue;
        {$WARN SYMBOL_PLATFORM OFF}
        if (not ShowAll) and ((LSR.Attr and faHidden) <> 0) then
          Continue;
        {$WARN SYMBOL_PLATFORM ON}
        if (not ShowAll) and string(LSR.Name).StartsWith('.') then
          Continue;

        Full := TPath.Combine(DirPath, LSR.Name);
        E.IsDir := (LSR.Attr and faDirectory) <> 0;
        if RelPrefix <> '' then
          E.Name := RelPrefix + '\' + LSR.Name
        else
          E.Name := LSR.Name;
        E.FullPath := Full;
        E.Size := LSR.Size;
        E.Modified := LSR.TimeStamp;

        if E.IsDir then
        begin
          if (ExtFilter = '') then
            Entries.Add(E);
          if Recursive and (ShowAll or not IsSkippedDir(LSR.Name)) then
            ScanDir(Full, E.Name);
        end
        else
        begin
          if (ExtFilter = '') or SameText(ExtractFileExt(LSR.Name), ExtFilter) then
            Entries.Add(E);
        end;
      until FindNext(LSR) <> 0;
    finally
      FindClose(LSR);
    end;
  end;

begin
  Target := Ctx.ResolvePath(Args.Positional(0, '.'));
  ShowAll := Args.HasFlag('all', 'a');
  Recursive := Args.HasFlag('recursive', 'r');
  ExtFilter := Args.FlagValue('ext', '', '');
  if (ExtFilter <> '') and not ExtFilter.StartsWith('.') then
    ExtFilter := '.' + ExtFilter;
  SortBy := LowerCase(Args.FlagValue('sort', 's', 'name'));

  if not TDirectory.Exists(Target) then
  begin
    if TFile.Exists(Target) then
    begin
      // Single file stat
      SR := Default(TSearchRec);
      if FindFirst(Target, faAnyFile, SR) = 0 then
      try
        JObj := TJSONObject.Create;
        JObj.AddPair('name', ExtractFileName(Target));
        JObj.AddPair('path', Target);
        JObj.AddPair('isDir', TJSONBool.Create(False));
        JObj.AddPair('size', TJSONNumber.Create(SR.Size));
        JObj.AddPair('modified', IsoTimestamp(SR.TimeStamp));
        Exit(TCommandResult.Ok(Format('%s  %s  %s',
          [FormatBytes(SR.Size), FormatDateTime('yyyy-mm-dd hh:nn', SR.TimeStamp), Target]), JObj));
      finally
        FindClose(SR);
      end;
    end;
    Exit(TCommandResult.Fail('Path not found: ' + Target));
  end;

  Entries := TList<TEntryInfo>.Create;
  try
    ScanDir(Target, '');

    Entries.Sort(TComparer<TEntryInfo>.Construct(
      function(const L, R: TEntryInfo): Integer
      begin
        if L.IsDir <> R.IsDir then
        begin
          if L.IsDir then Exit(-1) else Exit(1);
        end;
        if SortBy = 'size' then
          Result := CompareValue(R.Size, L.Size)
        else if SortBy = 'time' then
          Result := CompareDateTime(R.Modified, L.Modified)
        else
          Result := CompareText(L.Name, R.Name);
      end));

    JArr := TJSONArray.Create;
    SetLength(Rows, Entries.Count);
    for I := 0 to Entries.Count - 1 do
    begin
      Item := Entries[I];
      JObj := TJSONObject.Create;
      JObj.AddPair('name', Item.Name);
      JObj.AddPair('path', Item.FullPath);
      JObj.AddPair('type', IfThen(Item.IsDir, 'dir', 'file'));
      JObj.AddPair('size', TJSONNumber.Create(Item.Size));
      JObj.AddPair('modified', IsoTimestamp(Item.Modified));
      JArr.AddElement(JObj);

      var DisplayName := Item.Name;
      if Item.IsDir then
        DisplayName := TConsoleHelper.Colorize(Item.Name + '\', ANSI_BOLD + ANSI_CYAN, Ctx.NoColor);

      Rows[I] := TArray<string>.Create(
        IfThen(Item.IsDir, 'DIR', 'FILE'),
        IfThen(Item.IsDir, '-', FormatBytes(Item.Size)),
        FormatDateTime('yyyy-mm-dd hh:nn', Item.Modified),
        DisplayName
      );
    end;

    var Table := TConsoleHelper.RenderTable(
      ['TYPE', 'SIZE', 'MODIFIED', 'NAME'], Rows, Ctx.NoColor);
    Result := TCommandResult.Ok(Table, JArr);
  finally
    Entries.Free;
  end;
end;

function CmdTree(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Root: string;
  MaxDepth: Integer;
  ShowAll: Boolean;
  SB: TStringBuilder;
  TotalFiles, TotalDirs: Integer;

  procedure Walk(const Dir, Prefix: string; Depth: Integer; ParentNode: TJSONObject);
  var
    Items: TList<string>;
    Dirs, Files: TArray<string>;
    ChildrenArr: TJSONArray;
    I: Integer;
    ItemPath, Name, Connector, NextPrefix: string;
    IsDir, IsLast: Boolean;
    ChildObj: TJSONObject;
  begin
    if (MaxDepth > 0) and (Depth > MaxDepth) then
      Exit;

    Items := TList<string>.Create;
    try
      try
        Dirs := TDirectory.GetDirectories(Dir);
        Files := TDirectory.GetFiles(Dir);
      except
        Exit;
      end;
      TArray.Sort<string>(Dirs);
      TArray.Sort<string>(Files);

      for ItemPath in Dirs do
      begin
        Name := ExtractFileName(ItemPath);
        if (not ShowAll) and (Name.StartsWith('.') or IsSkippedDir(Name)) then
          Continue;
        Items.Add('D|' + ItemPath);
      end;
      for ItemPath in Files do
      begin
        Name := ExtractFileName(ItemPath);
        if (not ShowAll) and Name.StartsWith('.') then
          Continue;
        Items.Add('F|' + ItemPath);
      end;

      ChildrenArr := TJSONArray.Create;
      ParentNode.AddPair('children', ChildrenArr);

      for I := 0 to Items.Count - 1 do
      begin
        IsDir := Items[I][1] = 'D';
        ItemPath := Copy(Items[I], 3, MaxInt);
        Name := ExtractFileName(ItemPath);
        IsLast := (I = Items.Count - 1);
        Connector := IfThen(IsLast, '\-- ', '+-- ');
        NextPrefix := Prefix + IfThen(IsLast, '    ', '|   ');

        ChildObj := TJSONObject.Create;
        ChildObj.AddPair('name', Name);
        ChildObj.AddPair('type', IfThen(IsDir, 'dir', 'file'));
        ChildrenArr.AddElement(ChildObj);

        if IsDir then
        begin
          Inc(TotalDirs);
          SB.AppendLine(Prefix + Connector +
            TConsoleHelper.Colorize(Name + '\', ANSI_BOLD + ANSI_CYAN, Ctx.NoColor));
          Walk(ItemPath, NextPrefix, Depth + 1, ChildObj);
        end
        else
        begin
          Inc(TotalFiles);
          SB.AppendLine(Prefix + Connector + Name);
        end;
      end;
    finally
      Items.Free;
    end;
  end;

begin
  Root := Ctx.ResolvePath(Args.Positional(0, '.'));
  MaxDepth := Args.FlagInt('depth', 'd', 4);
  ShowAll := Args.HasFlag('all', 'a');

  if not TDirectory.Exists(Root) then
    Exit(TCommandResult.Fail('Directory not found: ' + Root));

  TotalFiles := 0;
  TotalDirs := 0;
  SB := TStringBuilder.Create;
  var RootJson := TJSONObject.Create;
  try
    RootJson.AddPair('root', Root);
    SB.AppendLine(TConsoleHelper.Colorize(Root, ANSI_BOLD + ANSI_CYAN, Ctx.NoColor));
    Walk(Root, '', 1, RootJson);
    SB.AppendLine(Format('%d directories, %d files', [TotalDirs, TotalFiles]));
    RootJson.AddPair('totalDirs', TJSONNumber.Create(TotalDirs));
    RootJson.AddPair('totalFiles', TJSONNumber.Create(TotalFiles));
    Result := TCommandResult.Ok(SB.ToString, RootJson);
  finally
    SB.Free;
  end;
end;

function CmdCat(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  FilePath: string;
  Lines: TArray<string>;
  StartLine, EndLine, I: Integer;
  ShowNums: Boolean;
  SB: TStringBuilder;
  JObj: TJSONObject;
begin
  if (Args.Count = 0) and Ctx.HasStdin then
  begin
    JObj := TJSONObject.Create;
    JObj.AddPair('content', Ctx.StdinText);
    Exit(TCommandResult.Ok(Ctx.StdinText, JObj));
  end;

  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: cat <file> [-n] [--start=1] [--end=100]'));

  FilePath := Ctx.ResolvePath(Args.Positional(0));
  if not TFile.Exists(FilePath) then
    Exit(TCommandResult.Fail('File not found: ' + FilePath));

  Lines := TFile.ReadAllLines(FilePath, TEncoding.UTF8);
  ShowNums := Args.HasFlag('numbers', 'n');
  StartLine := Max(1, Args.FlagInt('start', 's', 1));
  EndLine := Args.FlagInt('end', 'e', Length(Lines));
  if (EndLine <= 0) or (EndLine > Length(Lines)) then
    EndLine := Length(Lines);

  SB := TStringBuilder.Create;
  try
    for I := StartLine to EndLine do
    begin
      if ShowNums then
        SB.AppendFormat('%5d | %s' + sLineBreak, [I, Lines[I - 1]])
      else
        SB.AppendLine(Lines[I - 1]);
    end;

    JObj := TJSONObject.Create;
    JObj.AddPair('path', FilePath);
    JObj.AddPair('totalLines', TJSONNumber.Create(Length(Lines)));
    JObj.AddPair('startLine', TJSONNumber.Create(StartLine));
    JObj.AddPair('endLine', TJSONNumber.Create(EndLine));
    JObj.AddPair('content', SB.ToString);
    Result := TCommandResult.Ok(SB.ToString, JObj);
  finally
    SB.Free;
  end;
end;

function CmdHeadTail(Ctx: TExecContext; Args: TParsedArgs; IsTail: Boolean): TCommandResult;
var
  Count, StartIdx, EndIdx, I: Integer;
  Lines: TArray<string>;
  FilePath: string;
  SB: TStringBuilder;
  JObj: TJSONObject;
begin
  Count := Max(1, Args.FlagInt('lines', 'n', 20));
  if Args.Count > 0 then
  begin
    FilePath := Ctx.ResolvePath(Args.Positional(0));
    if not TFile.Exists(FilePath) then
      Exit(TCommandResult.Fail('File not found: ' + FilePath));
    Lines := TFile.ReadAllLines(FilePath, TEncoding.UTF8);
  end
  else if Ctx.HasStdin then
    Lines := Ctx.StdinText.Replace(#13#10, #10).Split([#10])
  else
    Exit(TCommandResult.Fail('Provide a file path or pipe input via stdin'));

  if Length(Lines) = 0 then
    Exit(TCommandResult.Ok(''));

  if IsTail then
  begin
    StartIdx := Max(0, Length(Lines) - Count);
    EndIdx := High(Lines);
  end
  else
  begin
    StartIdx := 0;
    EndIdx := Min(High(Lines), Count - 1);
  end;

  SB := TStringBuilder.Create;
  try
    for I := StartIdx to EndIdx do
      SB.AppendLine(Lines[I]);
    JObj := TJSONObject.Create;
    JObj.AddPair('lines', TJSONNumber.Create(EndIdx - StartIdx + 1));
    JObj.AddPair('content', SB.ToString);
    Result := TCommandResult.Ok(SB.ToString, JObj);
  finally
    SB.Free;
  end;
end;

function CmdStat(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Target: string;
  JObj: TJSONObject;
  IsDir: Boolean;
  Size: Int64;
  Created, Modified: TDateTime;
  SB: TStringBuilder;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: stat <path> [--hash]'));

  Target := Ctx.ResolvePath(Args.Positional(0));
  IsDir := TDirectory.Exists(Target);
  if (not IsDir) and (not TFile.Exists(Target)) then
    Exit(TCommandResult.Fail('Path not found: ' + Target));

  if IsDir then
  begin
    Size := 0;
    Created := TDirectory.GetCreationTime(Target);
    Modified := TDirectory.GetLastWriteTime(Target);
  end
  else
  begin
    Size := TFile.GetSize(Target);
    Created := TFile.GetCreationTime(Target);
    Modified := TFile.GetLastWriteTime(Target);
  end;

  JObj := TJSONObject.Create;
  JObj.AddPair('path', Target);
  JObj.AddPair('name', ExtractFileName(Target));
  JObj.AddPair('type', IfThen(IsDir, 'dir', 'file'));
  JObj.AddPair('size', TJSONNumber.Create(Size));
  JObj.AddPair('sizeHuman', FormatBytes(Size));
  JObj.AddPair('created', IsoTimestamp(Created));
  JObj.AddPair('modified', IsoTimestamp(Modified));

  SB := TStringBuilder.Create;
  try
    try
      SB.AppendLine('Path:     ' + Target);
      SB.AppendLine('Type:     ' + IfThen(IsDir, 'Directory', 'File'));
      if not IsDir then
        SB.AppendLine(Format('Size:     %s (%d bytes)', [FormatBytes(Size), Size]));
      SB.AppendLine('Created:  ' + IsoTimestamp(Created));
      SB.AppendLine('Modified: ' + IsoTimestamp(Modified));
      if (not IsDir) and Args.HasFlag('hash') then
      begin
        var Sha := THashSHA2.GetHashStringFromFile(Target, THashSHA2.TSHA2Version.SHA256);
        JObj.AddPair('sha256', Sha);
        SB.AppendLine('SHA256:   ' + Sha);
      end;
      Result := TCommandResult.Ok(SB.ToString, JObj);
    except
      JObj.Free;
      raise;
    end;
  finally
    SB.Free;
  end;
end;

function CmdWrite(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Target, Content, Dir: string;
  AppendMode: Boolean;
  JObj: TJSONObject;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: write <file> --content="text" [--append] (or pipe stdin)'));

  Target := Ctx.ResolvePath(Args.Positional(0));
  AppendMode := Args.HasFlag('append', 'a');

  if Args.HasFlag('content', 'c') then
  begin
    Content := Args.FlagValue('content', 'c');
    Content := StringReplace(Content, '\n', sLineBreak, [rfReplaceAll]);
    Content := StringReplace(Content, '\t', #9, [rfReplaceAll]);
  end
  else if Ctx.HasStdin then
    Content := Ctx.StdinText
  else
    Exit(TCommandResult.Fail('Provide --content="..." or pipe content via stdin'));

  Dir := ExtractFileDir(Target);
  if (Dir <> '') and not TDirectory.Exists(Dir) then
    TDirectory.CreateDirectory(Dir);

  if AppendMode then
    TFile.AppendAllText(Target, Content, TEncoding.UTF8)
  else
    TFile.WriteAllText(Target, Content, TEncoding.UTF8);

  var ByteLen := TEncoding.UTF8.GetByteCount(Content);
  JObj := TJSONObject.Create;
  JObj.AddPair('path', Target);
  JObj.AddPair('bytes', TJSONNumber.Create(ByteLen));
  JObj.AddPair('mode', IfThen(AppendMode, 'append', 'overwrite'));
  Result := TCommandResult.Ok(Format('Wrote %d bytes to %s', [ByteLen, Target]), JObj);
end;

function CmdEdit(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Target, FindStr, ReplaceStr, Original, Updated: string;
  ReplaceAll, DryRun: Boolean;
  StartLine, EndLine, CountReplaced, PosIdx: Integer;
  JObj: TJSONObject;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail(
      'Usage: edit <file> --find="old" --replace="new" [--all] [--dry-run]' + sLineBreak +
      '   or: edit <file> --start=10 --end=15 --content="replacement lines"'));

  Target := Ctx.ResolvePath(Args.Positional(0));
  if not TFile.Exists(Target) then
    Exit(TCommandResult.Fail('File not found: ' + Target));

  DryRun := Args.HasFlag('dry-run');

  // Mode 1: Line-range replacement
  if Args.HasFlag('start') then
  begin
    var Lines := TStringList.Create;
    try
      Lines.LoadFromFile(Target, TEncoding.UTF8);
      StartLine := Args.FlagInt('start', '', 1);
      EndLine := Args.FlagInt('end', '', StartLine);
      if (StartLine < 1) or (StartLine > Lines.Count + 1) or (EndLine < StartLine - 1) then
        Exit(TCommandResult.Fail(Format('Invalid line range %d..%d (file has %d lines)',
          [StartLine, EndLine, Lines.Count])));
      if EndLine > Lines.Count then
        EndLine := Lines.Count;

      var NewContent := Args.FlagValue('content', 'c', '');
      if NewContent <> '' then
      begin
        NewContent := StringReplace(NewContent, '\n', sLineBreak, [rfReplaceAll]);
        NewContent := StringReplace(NewContent, '\t', #9, [rfReplaceAll]);
      end;
      if (NewContent = '') and Ctx.HasStdin then
        NewContent := Ctx.StdinText;

      var I: Integer;
      for I := EndLine - 1 downto StartLine - 1 do
        Lines.Delete(I);

      if NewContent <> '' then
      begin
        var NewLines := NewContent.Replace(#13#10, #10).Split([#10]);
        for I := 0 to High(NewLines) do
          Lines.Insert(StartLine - 1 + I, NewLines[I]);
      end;

      if not DryRun then
        Lines.SaveToFile(Target, TEncoding.UTF8);

      JObj := TJSONObject.Create;
      JObj.AddPair('path', Target);
      JObj.AddPair('mode', 'line-range');
      JObj.AddPair('startLine', TJSONNumber.Create(StartLine));
      JObj.AddPair('endLine', TJSONNumber.Create(EndLine));
      JObj.AddPair('dryRun', TJSONBool.Create(DryRun));
      Exit(TCommandResult.Ok(Format('Replaced lines %d..%d in %s%s',
        [StartLine, EndLine, Target, IfThen(DryRun, ' (dry-run)', '')]), JObj));
    finally
      Lines.Free;
    end;
  end;

  // Mode 2: Exact substring find & replace
  if not Args.HasFlag('find') then
    Exit(TCommandResult.Fail('Specify --find="..." --replace="..." or --start=N --end=M --content="..."'));

  FindStr := Args.FlagValue('find');
  ReplaceStr := Args.FlagValue('replace', '', '');
  ReplaceAll := Args.HasFlag('all');

  Original := TFile.ReadAllText(Target, TEncoding.UTF8);
  PosIdx := Pos(FindStr, Original);
  if PosIdx = 0 then
    Exit(TCommandResult.Fail('Target text not found in ' + Target));

  if ReplaceAll then
  begin
    CountReplaced := 0;
    var SearchFrom := 1;
    while True do
    begin
      PosIdx := Pos(FindStr, Original, SearchFrom);
      if PosIdx = 0 then Break;
      Inc(CountReplaced);
      SearchFrom := PosIdx + Length(FindStr);
    end;
    Updated := StringReplace(Original, FindStr, ReplaceStr, [rfReplaceAll]);
  end
  else
  begin
    CountReplaced := 1;
    Updated := Copy(Original, 1, PosIdx - 1) + ReplaceStr +
               Copy(Original, PosIdx + Length(FindStr), MaxInt);
  end;

  if not DryRun then
    TFile.WriteAllText(Target, Updated, TEncoding.UTF8);

  JObj := TJSONObject.Create;
  JObj.AddPair('path', Target);
  JObj.AddPair('replacements', TJSONNumber.Create(CountReplaced));
  JObj.AddPair('dryRun', TJSONBool.Create(DryRun));
  Result := TCommandResult.Ok(Format('Applied %d replacement(s) in %s%s',
    [CountReplaced, Target, IfThen(DryRun, ' (dry-run)', '')]), JObj);
end;

function CmdMkdir(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Target: string;
  JObj: TJSONObject;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: mkdir <dir>'));
  Target := Ctx.ResolvePath(Args.Positional(0));
  TDirectory.CreateDirectory(Target);
  JObj := TJSONObject.Create;
  JObj.AddPair('created', Target);
  Result := TCommandResult.Ok('Created directory: ' + Target, JObj);
end;

function CmdTouch(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Target: string;
  JObj: TJSONObject;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: touch <file>'));
  Target := Ctx.ResolvePath(Args.Positional(0));
  if TFile.Exists(Target) then
    TFile.SetLastWriteTime(Target, Now)
  else
    TFile.WriteAllText(Target, '', TEncoding.UTF8);
  JObj := TJSONObject.Create;
  JObj.AddPair('path', Target);
  Result := TCommandResult.Ok('Touched: ' + Target, JObj);
end;

function CmdCp(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Src, Dst: string;
  JObj: TJSONObject;
begin
  if Args.Count < 2 then
    Exit(TCommandResult.Fail('Usage: cp <source> <dest>'));
  Src := Ctx.ResolvePath(Args.Positional(0));
  Dst := Ctx.ResolvePath(Args.Positional(1));

  if TFile.Exists(Src) then
  begin
    if TDirectory.Exists(Dst) then
      Dst := TPath.Combine(Dst, ExtractFileName(Src));
    TFile.Copy(Src, Dst, True);
  end
  else if TDirectory.Exists(Src) then
    TDirectory.Copy(Src, Dst)
  else
    Exit(TCommandResult.Fail('Source not found: ' + Src));

  JObj := TJSONObject.Create;
  JObj.AddPair('source', Src);
  JObj.AddPair('destination', Dst);
  Result := TCommandResult.Ok(Format('Copied %s -> %s', [Src, Dst]), JObj);
end;

function CmdMv(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Src, Dst: string;
  JObj: TJSONObject;
begin
  if Args.Count < 2 then
    Exit(TCommandResult.Fail('Usage: mv <source> <dest>'));
  Src := Ctx.ResolvePath(Args.Positional(0));
  Dst := Ctx.ResolvePath(Args.Positional(1));

  if TFile.Exists(Src) then
  begin
    if TDirectory.Exists(Dst) then
      Dst := TPath.Combine(Dst, ExtractFileName(Src));
    if TFile.Exists(Dst) then
      TFile.Delete(Dst);
    TFile.Move(Src, Dst);
  end
  else if TDirectory.Exists(Src) then
    TDirectory.Move(Src, Dst)
  else
    Exit(TCommandResult.Fail('Source not found: ' + Src));

  JObj := TJSONObject.Create;
  JObj.AddPair('source', Src);
  JObj.AddPair('destination', Dst);
  Result := TCommandResult.Ok(Format('Moved %s -> %s', [Src, Dst]), JObj);
end;

function CmdRm(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Target: string;
  Recursive, DryRun: Boolean;
  JObj: TJSONObject;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: rm <path> [-r] [--dry-run]'));
  Target := Ctx.ResolvePath(Args.Positional(0));
  Recursive := Args.HasFlag('recursive', 'r');
  DryRun := Args.HasFlag('dry-run');

  if TFile.Exists(Target) then
  begin
    if not DryRun then
      TFile.Delete(Target);
  end
  else if TDirectory.Exists(Target) then
  begin
    if not Recursive then
      Exit(TCommandResult.Fail('Target is a directory; pass -r to remove recursively: ' + Target));
    if not DryRun then
      TDirectory.Delete(Target, True);
  end
  else
    Exit(TCommandResult.Fail('Path not found: ' + Target));

  JObj := TJSONObject.Create;
  JObj.AddPair('removed', Target);
  JObj.AddPair('dryRun', TJSONBool.Create(DryRun));
  Result := TCommandResult.Ok(Format('Removed %s%s',
    [Target, IfThen(DryRun, ' (dry-run)', '')]), JObj);
end;

function CmdFind(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Root, Pattern, ExtFilter: string;
  MaxResults: Integer;
  ShowAll: Boolean;
  Matches: TList<string>;
  JArr: TJSONArray;
  SB: TStringBuilder;

  procedure Walk(const Dir: string);
  var
    F, D, Name: string;
  begin
    if Matches.Count >= MaxResults then Exit;
    try
      for F in TDirectory.GetFiles(Dir) do
      begin
        if Matches.Count >= MaxResults then Exit;
        Name := ExtractFileName(F);
        if (ExtFilter <> '') and not SameText(ExtractFileExt(Name), ExtFilter) then
          Continue;
        if (Pattern = '') or MatchesMask(Name, Pattern) then
          Matches.Add(F);
      end;
      for D in TDirectory.GetDirectories(Dir) do
      begin
        if Matches.Count >= MaxResults then Exit;
        Name := ExtractFileName(D);
        if (not ShowAll) and (Name.StartsWith('.') or IsSkippedDir(Name)) then
          Continue;
        Walk(D);
      end;
    except
      // Skip inaccessible directories
    end;
  end;

begin
  Pattern := Args.Positional(0, '*');
  Root := Ctx.ResolvePath(Args.Positional(1, '.'));
  ExtFilter := Args.FlagValue('ext', '', '');
  if (ExtFilter <> '') and not ExtFilter.StartsWith('.') then
    ExtFilter := '.' + ExtFilter;
  MaxResults := Max(1, Args.FlagInt('max', 'm', 500));
  ShowAll := Args.HasFlag('all', 'a');

  if not TDirectory.Exists(Root) then
    Exit(TCommandResult.Fail('Directory not found: ' + Root));

  Matches := TList<string>.Create;
  SB := TStringBuilder.Create;
  JArr := TJSONArray.Create;
  try
    Walk(Root);
    for var M in Matches do
    begin
      SB.AppendLine(M);
      JArr.Add(M);
    end;
    Result := TCommandResult.Ok(SB.ToString, JArr);
  finally
    SB.Free;
    Matches.Free;
  end;
end;

function CmdHash(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Algo, Target, Digest: string;
  JObj: TJSONObject;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: hash <file> [--algo=sha256|sha1|md5]'));

  Target := Ctx.ResolvePath(Args.Positional(0));
  Algo := LowerCase(Args.FlagValue('algo', 'a', 'sha256'));
  if not TFile.Exists(Target) then
    Exit(TCommandResult.Fail('File not found: ' + Target));

  if Algo = 'md5' then
    Digest := THashMD5.GetHashStringFromFile(Target)
  else if Algo = 'sha1' then
    Digest := THashSHA1.GetHashStringFromFile(Target)
  else
  begin
    Algo := 'sha256';
    Digest := THashSHA2.GetHashStringFromFile(Target, THashSHA2.TSHA2Version.SHA256);
  end;

  JObj := TJSONObject.Create;
  JObj.AddPair('path', Target);
  JObj.AddPair('algorithm', Algo);
  JObj.AddPair('hash', Digest);
  Result := TCommandResult.Ok(Format('%s  %s', [Digest, Target]), JObj);
end;

function CmdDiff(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  FileA, FileB: string;
  LinesA, LinesB: TArray<string>;
  MaxLen, I, DiffCount: Integer;
  SB: TStringBuilder;
  JArr: TJSONArray;
  JObj: TJSONObject;
begin
  if Args.Count < 2 then
    Exit(TCommandResult.Fail('Usage: diff <fileA> <fileB>'));

  FileA := Ctx.ResolvePath(Args.Positional(0));
  FileB := Ctx.ResolvePath(Args.Positional(1));
  if not TFile.Exists(FileA) then Exit(TCommandResult.Fail('File not found: ' + FileA));
  if not TFile.Exists(FileB) then Exit(TCommandResult.Fail('File not found: ' + FileB));

  LinesA := TFile.ReadAllLines(FileA, TEncoding.UTF8);
  LinesB := TFile.ReadAllLines(FileB, TEncoding.UTF8);
  MaxLen := Max(Length(LinesA), Length(LinesB));
  DiffCount := 0;

  SB := TStringBuilder.Create;
  JArr := TJSONArray.Create;
  try
    SB.AppendLine('--- ' + FileA);
    SB.AppendLine('+++ ' + FileB);
    for I := 0 to MaxLen - 1 do
    begin
      var LA := '';
      var LB := '';
      var HasA := I < Length(LinesA);
      var HasB := I < Length(LinesB);
      if HasA then LA := LinesA[I];
      if HasB then LB := LinesB[I];
      if (HasA <> HasB) or (LA <> LB) then
      begin
        Inc(DiffCount);
        var Entry := TJSONObject.Create;
        Entry.AddPair('line', TJSONNumber.Create(I + 1));
        if HasA then
        begin
          Entry.AddPair('old', LA);
          SB.AppendLine(TConsoleHelper.Colorize(Format('-%4d | %s', [I + 1, LA]), ANSI_RED, Ctx.NoColor));
        end;
        if HasB then
        begin
          Entry.AddPair('new', LB);
          SB.AppendLine(TConsoleHelper.Colorize(Format('+%4d | %s', [I + 1, LB]), ANSI_GREEN, Ctx.NoColor));
        end;
        JArr.AddElement(Entry);
      end;
    end;

    JObj := TJSONObject.Create;
    JObj.AddPair('fileA', FileA);
    JObj.AddPair('fileB', FileB);
    JObj.AddPair('differences', TJSONNumber.Create(DiffCount));
    JObj.AddPair('changes', JArr);

    if DiffCount = 0 then
      Result := TCommandResult.Ok('Files are identical.', JObj)
    else
      Result := TCommandResult.Ok(SB.ToString, JObj);
  finally
    SB.Free;
  end;
end;

function CmdZip(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Src, Dest: string;
  Zip: TZipFile;
  JObj: TJSONObject;
begin
  if Args.Count < 2 then
    Exit(TCommandResult.Fail('Usage: zip <source-file-or-dir> <archive.zip>'));

  Src := Ctx.ResolvePath(Args.Positional(0));
  Dest := Ctx.ResolvePath(Args.Positional(1));

  if not TDirectory.Exists(Src) and not TFile.Exists(Src) then
    Exit(TCommandResult.Fail('Source not found: ' + Src));

  if TFile.Exists(Dest) then
    TFile.Delete(Dest);

  if TDirectory.Exists(Src) then
    TZipFile.ZipDirectoryContents(Dest, Src)
  else
  begin
    Zip := TZipFile.Create;
    try
      Zip.Open(Dest, zmWrite);
      Zip.Add(Src, ExtractFileName(Src));
      Zip.Close;
    finally
      Zip.Free;
    end;
  end;

  JObj := TJSONObject.Create;
  JObj.AddPair('source', Src);
  JObj.AddPair('archive', Dest);
  JObj.AddPair('size', TJSONNumber.Create(TFile.GetSize(Dest)));
  Result := TCommandResult.Ok(Format('Created %s (%s)', [Dest, FormatBytes(TFile.GetSize(Dest))]), JObj);
end;

function CmdUnzip(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Archive, Dest: string;
  JObj: TJSONObject;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: unzip <archive.zip> [dest-dir]'));

  Archive := Ctx.ResolvePath(Args.Positional(0));
  if not TFile.Exists(Archive) then
    Exit(TCommandResult.Fail('Archive not found: ' + Archive));

  Dest := Ctx.ResolvePath(Args.Positional(1, '.'));
  if not TDirectory.Exists(Dest) then
    TDirectory.CreateDirectory(Dest);

  TZipFile.ExtractZipFile(Archive, Dest);
  JObj := TJSONObject.Create;
  JObj.AddPair('archive', Archive);
  JObj.AddPair('destination', Dest);
  Result := TCommandResult.Ok(Format('Extracted %s -> %s', [Archive, Dest]), JObj);
end;

function CmdDu(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
type
  TDirSize = record
    Path: string;
    Bytes: Int64;
    Files: Integer;
  end;
var
  Root: string;
  Items: TList<TDirSize>;

  function CalcDir(const Dir: string; out FileCount: Integer): Int64;
  var
    SR: TSearchRec;
    SubCnt: Integer;
    FullPath: string;
  begin
    Result := 0;
    FileCount := 0;
    if System.SysUtils.FindFirst(TPath.Combine(Dir, '*'), faAnyFile, SR) = 0 then
    try
      repeat
        var EntryName := string(SR.Name);
        if (EntryName = '.') or (EntryName = '..') then Continue;
        // Skip directory junctions/symlinks (FILE_ATTRIBUTE_REPARSE_POINT = $0400)
        if (SR.Attr and $0400) <> 0 then Continue;
        FullPath := TPath.Combine(Dir, EntryName);
        if (SR.Attr and faDirectory) <> 0 then
        begin
          Inc(Result, CalcDir(FullPath, SubCnt));
          Inc(FileCount, SubCnt);
        end
        else
        begin
          Inc(Result, SR.Size);
          Inc(FileCount);
        end;
      until System.SysUtils.FindNext(SR) <> 0;
    finally
      System.SysUtils.FindClose(SR);
    end;
  end;

var
  D: string;
  DS: TDirSize;
  TotalBytes: Int64;
  TotalFiles, FC: Integer;
  JArr: TJSONArray;
  Rows: TArray<TArray<string>>;
  I: Integer;
begin
  Root := Ctx.ResolvePath(Args.Positional(0, '.'));
  if not TDirectory.Exists(Root) then
    Exit(TCommandResult.Fail('Directory not found: ' + Root));

  Items := TList<TDirSize>.Create;
  try
    TotalBytes := 0;
    TotalFiles := 0;

    // Direct files in root
    var RootFilesBytes: Int64 := 0;
    var RootFilesCount := 0;
    for var F in TDirectory.GetFiles(Root) do
    begin
      Inc(RootFilesBytes, TFile.GetSize(F));
      Inc(RootFilesCount);
    end;
    if RootFilesCount > 0 then
    begin
      DS.Path := '. (root files)';
      DS.Bytes := RootFilesBytes;
      DS.Files := RootFilesCount;
      Items.Add(DS);
      Inc(TotalBytes, RootFilesBytes);
      Inc(TotalFiles, RootFilesCount);
    end;

    for D in TDirectory.GetDirectories(Root) do
    begin
      DS.Path := ExtractFileName(D) + '\';
      DS.Bytes := CalcDir(D, FC);
      DS.Files := FC;
      Items.Add(DS);
      Inc(TotalBytes, DS.Bytes);
      Inc(TotalFiles, DS.Files);
    end;

    Items.Sort(TComparer<TDirSize>.Construct(
      function(const L, R: TDirSize): Integer
      begin
        Result := CompareValue(R.Bytes, L.Bytes);
      end));

    JArr := TJSONArray.Create;
    SetLength(Rows, Items.Count + 1);
    for I := 0 to Items.Count - 1 do
    begin
      var JItem := TJSONObject.Create;
      JItem.AddPair('path', Items[I].Path);
      JItem.AddPair('bytes', TJSONNumber.Create(Items[I].Bytes));
      JItem.AddPair('sizeHuman', FormatBytes(Items[I].Bytes));
      JItem.AddPair('files', TJSONNumber.Create(Items[I].Files));
      JArr.AddElement(JItem);
      Rows[I] := [FormatBytes(Items[I].Bytes), IntToStr(Items[I].Files), Items[I].Path];
    end;
    Rows[Items.Count] := [FormatBytes(TotalBytes), IntToStr(TotalFiles), 'TOTAL'];

    Result := TCommandResult.Ok(
      TConsoleHelper.RenderTable(['SIZE', 'FILES', 'DIRECTORY'], Rows, Ctx.NoColor), JArr);
  finally
    Items.Free;
  end;
end;

function CmdSort(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Lines: TArray<string>;
  Rev, Unique, IgnoreCase: Boolean;
  OutList: TList<string>;
  I: Integer;
  SB: TStringBuilder;
  JArr: TJSONArray;
begin
  if Args.Count > 0 then
  begin
    var P := Ctx.ResolvePath(Args.Positional(0));
    if not TFile.Exists(P) then Exit(TCommandResult.Fail('File not found: ' + P));
    Lines := TFile.ReadAllLines(P, TEncoding.UTF8);
  end
  else if Ctx.HasStdin then
    Lines := Ctx.StdinText.Replace(#13#10, #10).Split([#10])
  else
    Exit(TCommandResult.Fail('Usage: sort [file] [-r] [-u] [-i] (or pipe stdin)'));

  Rev := Args.HasFlag('reverse', 'r');
  Unique := Args.HasFlag('unique', 'u');
  IgnoreCase := Args.HasFlag('ignore-case', 'i');

  TArray.Sort<string>(Lines, TComparer<string>.Construct(
    function(const L, R: string): Integer
    begin
      if IgnoreCase then Result := CompareText(L, R)
      else Result := CompareStr(L, R);
      if Rev then Result := -Result;
    end));

  OutList := TList<string>.Create;
  SB := TStringBuilder.Create;
  JArr := TJSONArray.Create;
  try
    for I := 0 to High(Lines) do
    begin
      if Unique and (OutList.Count > 0) then
      begin
        if IgnoreCase and SameText(OutList.Last, Lines[I]) then Continue;
        if (not IgnoreCase) and (OutList.Last = Lines[I]) then Continue;
      end;
      OutList.Add(Lines[I]);
      SB.AppendLine(Lines[I]);
      JArr.Add(Lines[I]);
    end;
    Result := TCommandResult.Ok(SB.ToString, JArr);
  finally
    SB.Free;
    OutList.Free;
  end;
end;

function CmdUniq(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Lines: TArray<string>;
  ShowCount: Boolean;
  Counts: TDictionary<string, Integer>;
  Order: TList<string>;
  L: string;
  C: Integer;
  SB: TStringBuilder;
  JArr: TJSONArray;
begin
  if Args.Count > 0 then
  begin
    var P := Ctx.ResolvePath(Args.Positional(0));
    if not TFile.Exists(P) then Exit(TCommandResult.Fail('File not found: ' + P));
    Lines := TFile.ReadAllLines(P, TEncoding.UTF8);
  end
  else if Ctx.HasStdin then
    Lines := Ctx.StdinText.Replace(#13#10, #10).Split([#10])
  else
    Exit(TCommandResult.Fail('Usage: uniq [file] [-c] (or pipe stdin)'));

  ShowCount := Args.HasFlag('count', 'c');
  Counts := TDictionary<string, Integer>.Create;
  Order := TList<string>.Create;
  SB := TStringBuilder.Create;
  JArr := TJSONArray.Create;
  try
    for L in Lines do
    begin
      if Counts.TryGetValue(L, C) then
        Counts[L] := C + 1
      else
      begin
        Counts.Add(L, 1);
        Order.Add(L);
      end;
    end;

    for L in Order do
    begin
      C := Counts[L];
      if ShowCount then
      begin
        SB.AppendFormat('%6d  %s' + sLineBreak, [C, L]);
        var JItem := TJSONObject.Create;
        JItem.AddPair('count', TJSONNumber.Create(C));
        JItem.AddPair('line', L);
        JArr.AddElement(JItem);
      end
      else
      begin
        SB.AppendLine(L);
        JArr.Add(L);
      end;
    end;
    Result := TCommandResult.Ok(SB.ToString, JArr);
  finally
    SB.Free;
    Order.Free;
    Counts.Free;
  end;
end;

function CmdExists(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Target: string;
  IsFile, IsDir: Boolean;
  JObj: TJSONObject;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: exists <path>'));
  Target := Ctx.ResolvePath(Args.Positional(0));
  IsFile := TFile.Exists(Target);
  IsDir := TDirectory.Exists(Target);

  JObj := TJSONObject.Create;
  JObj.AddPair('path', Target);
  JObj.AddPair('exists', TJSONBool.Create(IsFile or IsDir));
  JObj.AddPair('isFile', TJSONBool.Create(IsFile));
  JObj.AddPair('isDir', TJSONBool.Create(IsDir));

  if IsFile then Result := TCommandResult.Ok('file: ' + Target, JObj)
  else if IsDir then Result := TCommandResult.Ok('dir: ' + Target, JObj)
  else Result := TCommandResult.Fail('Not found: ' + Target, 1, JObj);
end;

function CmdEol(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Action, Target, ExtFilter, Style: string;
  JArr: TJSONArray;
  SB: TStringBuilder;
  FixedCount: Integer;

  procedure ProcessFile(const FilePath: string);
  var
    Raw, Updated, FileExt: string;
    HasCrLf, HasLfOnly: Boolean;
    JItem: TJSONObject;
    I: Integer;
    SniffBuf: array[0..4095] of Byte;
    FS: TFileStream;
    ReadCnt: Integer;
  begin
    FileExt := LowerCase(ExtractFileExt(FilePath));
    if (ExtFilter <> '') and not SameText(FileExt, ExtFilter) then Exit;
    // Never touch known binary files or files > 10 MB
    if (FileExt = '.exe') or (FileExt = '.dll') or (FileExt = '.dcu') or (FileExt = '.bpl') or
       (FileExt = '.dcp') or (FileExt = '.res') or (FileExt = '.ico') or (FileExt = '.png') or
       (FileExt = '.jpg') or (FileExt = '.jpeg') or (FileExt = '.gif') or (FileExt = '.bmp') or
       (FileExt = '.zip') or (FileExt = '.7z') or (FileExt = '.pdf') or (FileExt = '.db') or
       (FileExt = '.sqlite') or (FileExt = '.lib') or (FileExt = '.obj') or (FileExt = '.rsm') then
      Exit;
    try
      if TFile.GetSize(FilePath) > 10 * 1024 * 1024 then Exit;
      FS := TFileStream.Create(FilePath, fmOpenRead or fmShareDenyNone);
      try
        ReadCnt := FS.Read(SniffBuf[0], SizeOf(SniffBuf));
        for I := 0 to ReadCnt - 1 do
          if SniffBuf[I] = 0 then Exit; // Binary file (contains NUL byte)
      finally
        FS.Free;
      end;
      Raw := TFile.ReadAllText(FilePath, TEncoding.UTF8);
    except
      Exit;
    end;
    HasCrLf := False;
    HasLfOnly := False;
    for I := 1 to Length(Raw) do
    begin
      if Raw[I] = #10 then
      begin
        if (I > 1) and (Raw[I - 1] = #13) then
          HasCrLf := True
        else
          HasLfOnly := True;
        if HasCrLf and HasLfOnly then Break;
      end;
    end;

    var Detected := 'none';
    if HasCrLf and HasLfOnly then Detected := 'mixed'
    else if HasCrLf then Detected := 'crlf'
    else if HasLfOnly then Detected := 'lf';

    if Action = 'fix' then
    begin
      if SameText(Style, 'lf') then
        Updated := StringReplace(Raw, #13#10, #10, [rfReplaceAll])
      else
      begin
        Updated := StringReplace(Raw, #13#10, #10, [rfReplaceAll]);
        Updated := StringReplace(Updated, #10, #13#10, [rfReplaceAll]);
      end;
      if Updated <> Raw then
      begin
        TFile.WriteAllText(FilePath, Updated, TEncoding.UTF8);
        Inc(FixedCount);
        SB.AppendLine(Format('[FIXED -> %s] %s', [UpperCase(Style), FilePath]));
        JItem := TJSONObject.Create;
        JItem.AddPair('file', FilePath);
        JItem.AddPair('previous', Detected);
        JItem.AddPair('current', LowerCase(Style));
        JArr.AddElement(JItem);
      end;
    end
    else
    begin
      SB.AppendLine(Format('[%-5s] %s', [UpperCase(Detected), FilePath]));
      JItem := TJSONObject.Create;
      JItem.AddPair('file', FilePath);
      JItem.AddPair('eol', Detected);
      JArr.AddElement(JItem);
    end;
  end;

  procedure Walk(const Dir: string);
  var
    F, D, Name: string;
  begin
    try
      for F in TDirectory.GetFiles(Dir) do ProcessFile(F);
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
  Action := LowerCase(Args.Positional(0, 'check'));
  Target := Ctx.ResolvePath(Args.Positional(1, '.'));
  ExtFilter := Args.FlagValue('ext', '', '*');
  if (ExtFilter <> '') and (ExtFilter <> '*') and not ExtFilter.StartsWith('.') then
    ExtFilter := '.' + ExtFilter;
  if ExtFilter = '*' then ExtFilter := '';
  Style := LowerCase(Args.FlagValue('style', 's', 'crlf'));
  FixedCount := 0;

  JArr := TJSONArray.Create;
  SB := TStringBuilder.Create;
  try
    if TFile.Exists(Target) then ProcessFile(Target)
    else if TDirectory.Exists(Target) then Walk(Target)
    else
    begin
      JArr.Free;
      Exit(TCommandResult.Fail('Path not found: ' + Target));
    end;

    if Action = 'fix' then
      SB.AppendLine(Format('Converted %d file(s) to %s', [FixedCount, UpperCase(Style)]));
    Result := TCommandResult.Ok(SB.ToString, JArr);
  finally
    SB.Free;
  end;
end;

procedure RegisterFilesystemCommands;
var
  Reg: TCommandRegistry;
  M: TCommandMeta;
begin
  Reg := TCommandRegistry.Instance;

  M := Default(TCommandMeta);
  M.Name := 'pwd'; M.Category := 'filesystem';
  M.Summary := 'Print current working directory';
  M.Usage := 'pwd';
  Reg.RegisterCommand(M, CmdPwd);

  M := Default(TCommandMeta);
  M.Name := 'cd'; M.Category := 'filesystem';
  M.Summary := 'Change current working directory';
  M.Usage := 'cd <dir>';
  M.Params := [TCommandParamSpec.Create('dir', 'string', 'Target directory path', False, '~')];
  Reg.RegisterCommand(M, CmdCd);

  M := Default(TCommandMeta);
  M.Name := 'ls'; M.Category := 'filesystem';
  M.Summary := 'List files and directories with metadata';
  M.Usage := 'ls [path] [-a] [-r] [--ext=.pas] [--sort=name|size|time]';
  M.Examples := ['ls', 'ls src -r --ext=.pas --json'];
  M.Params := [
    TCommandParamSpec.Create('path', 'string', 'Directory or file path', False, '.'),
    TCommandParamSpec.Create('all', 'boolean', 'Include hidden/dot files'),
    TCommandParamSpec.Create('recursive', 'boolean', 'Recurse subdirectories'),
    TCommandParamSpec.Create('ext', 'string', 'Filter by file extension')
  ];
  Reg.RegisterCommand(M, CmdLs);

  M := Default(TCommandMeta);
  M.Name := 'tree'; M.Category := 'filesystem';
  M.Summary := 'Display directory structure as a tree';
  M.Usage := 'tree [path] [--depth=4] [-a]';
  M.Params := [
    TCommandParamSpec.Create('path', 'string', 'Root directory', False, '.'),
    TCommandParamSpec.Create('depth', 'integer', 'Maximum depth', False, '4')
  ];
  Reg.RegisterCommand(M, CmdTree);

  M := Default(TCommandMeta);
  M.Name := 'cat'; M.Category := 'filesystem';
  M.Summary := 'Read file contents with optional line numbers and line range';
  M.Usage := 'cat <file> [-n] [--start=1] [--end=100]';
  M.Params := [
    TCommandParamSpec.Create('file', 'string', 'Path to file', True),
    TCommandParamSpec.Create('start', 'integer', 'Start line (1-based)', False, '1'),
    TCommandParamSpec.Create('end', 'integer', 'End line (inclusive)')
  ];
  Reg.RegisterCommand(M, CmdCat);

  M := Default(TCommandMeta);
  M.Name := 'head'; M.Category := 'filesystem';
  M.Summary := 'Show first N lines of a file or stdin';
  M.Usage := 'head [file] [-n 20]';
  Reg.RegisterCommand(M, function(Ctx: TExecContext; Args: TParsedArgs): TCommandResult
    begin Result := CmdHeadTail(Ctx, Args, False); end);

  M := Default(TCommandMeta);
  M.Name := 'tail'; M.Category := 'filesystem';
  M.Summary := 'Show last N lines of a file or stdin';
  M.Usage := 'tail [file] [-n 20]';
  Reg.RegisterCommand(M, function(Ctx: TExecContext; Args: TParsedArgs): TCommandResult
    begin Result := CmdHeadTail(Ctx, Args, True); end);

  M := Default(TCommandMeta);
  M.Name := 'stat'; M.Category := 'filesystem';
  M.Summary := 'Inspect file or directory metadata and optional SHA256 hash';
  M.Usage := 'stat <path> [--hash]';
  Reg.RegisterCommand(M, CmdStat);

  M := Default(TCommandMeta);
  M.Name := 'write'; M.Category := 'filesystem';
  M.Summary := 'Write or append UTF-8 text to a file (creating parent dirs)';
  M.Usage := 'write <file> --content="text" [--append]';
  M.IsDestructive := True;
  M.Params := [
    TCommandParamSpec.Create('file', 'string', 'Target file path', True),
    TCommandParamSpec.Create('content', 'string', 'Text content to write', True),
    TCommandParamSpec.Create('append', 'boolean', 'Append instead of overwrite')
  ];
  Reg.RegisterCommand(M, CmdWrite);

  M := Default(TCommandMeta);
  M.Name := 'edit'; M.Category := 'filesystem';
  M.Summary := 'Surgical file editor (exact find/replace or line-range replace)';
  M.Usage := 'edit <file> --find="old" --replace="new" [--all] [--dry-run]';
  M.IsDestructive := True;
  M.Params := [
    TCommandParamSpec.Create('file', 'string', 'Target file path', True),
    TCommandParamSpec.Create('find', 'string', 'Exact text to find'),
    TCommandParamSpec.Create('replace', 'string', 'Replacement text'),
    TCommandParamSpec.Create('start', 'integer', 'Start line for line-range edit'),
    TCommandParamSpec.Create('end', 'integer', 'End line for line-range edit'),
    TCommandParamSpec.Create('content', 'string', 'New lines for line-range edit')
  ];
  Reg.RegisterCommand(M, CmdEdit);

  M := Default(TCommandMeta);
  M.Name := 'mkdir'; M.Category := 'filesystem';
  M.Summary := 'Create directory (including parent directories)';
  M.Usage := 'mkdir <dir>';
  Reg.RegisterCommand(M, CmdMkdir);

  M := Default(TCommandMeta);
  M.Name := 'touch'; M.Category := 'filesystem';
  M.Summary := 'Create empty file or update modified timestamp';
  M.Usage := 'touch <file>';
  Reg.RegisterCommand(M, CmdTouch);

  M := Default(TCommandMeta);
  M.Name := 'cp'; M.Category := 'filesystem';
  M.Summary := 'Copy file or directory';
  M.Usage := 'cp <source> <dest>';
  Reg.RegisterCommand(M, CmdCp);

  M := Default(TCommandMeta);
  M.Name := 'mv'; M.Category := 'filesystem';
  M.Summary := 'Move or rename file or directory';
  M.Usage := 'mv <source> <dest>';
  M.IsDestructive := True;
  Reg.RegisterCommand(M, CmdMv);

  M := Default(TCommandMeta);
  M.Name := 'rm'; M.Category := 'filesystem';
  M.Summary := 'Remove file or directory (-r for recursive, --dry-run to preview)';
  M.Usage := 'rm <path> [-r] [--dry-run]';
  M.IsDestructive := True;
  Reg.RegisterCommand(M, CmdRm);

  M := Default(TCommandMeta);
  M.Name := 'find'; M.Category := 'filesystem';
  M.Summary := 'Recursively find files matching a glob pattern or extension';
  M.Usage := 'find [pattern] [dir] [--ext=.pas] [--max=500]';
  Reg.RegisterCommand(M, CmdFind);

  M := Default(TCommandMeta);
  M.Name := 'hash'; M.Category := 'filesystem';
  M.Summary := 'Compute SHA256, SHA1, or MD5 hash of a file';
  M.Usage := 'hash <file> [--algo=sha256|sha1|md5]';
  Reg.RegisterCommand(M, CmdHash);

  M := Default(TCommandMeta);
  M.Name := 'diff'; M.Category := 'filesystem';
  M.Summary := 'Compare two files line by line';
  M.Usage := 'diff <fileA> <fileB>';
  Reg.RegisterCommand(M, CmdDiff);

  M := Default(TCommandMeta);
  M.Name := 'zip'; M.Category := 'filesystem';
  M.Summary := 'Compress a file or directory into a .zip archive';
  M.Usage := 'zip <source> <archive.zip>';
  Reg.RegisterCommand(M, CmdZip);

  M := Default(TCommandMeta);
  M.Name := 'unzip'; M.Category := 'filesystem';
  M.Summary := 'Extract a .zip archive to a directory';
  M.Usage := 'unzip <archive.zip> [dest-dir]';
  Reg.RegisterCommand(M, CmdUnzip);

  M := Default(TCommandMeta);
  M.Name := 'du'; M.Category := 'filesystem';
  M.Summary := 'Disk usage summary per directory sorted by size';
  M.Usage := 'du [dir]';
  Reg.RegisterCommand(M, CmdDu);

  M := Default(TCommandMeta);
  M.Name := 'sort'; M.Category := 'filesystem';
  M.Summary := 'Sort lines from a file or stdin (-r reverse, -u unique, -i ignore-case)';
  M.Usage := 'sort [file] [-r] [-u] [-i]';
  Reg.RegisterCommand(M, CmdSort);

  M := Default(TCommandMeta);
  M.Name := 'uniq'; M.Category := 'filesystem';
  M.Summary := 'Deduplicate lines from a file or stdin (-c with counts)';
  M.Usage := 'uniq [file] [-c]';
  Reg.RegisterCommand(M, CmdUniq);

  M := Default(TCommandMeta);
  M.Name := 'exists'; M.Category := 'filesystem';
  M.Summary := 'Check whether a file or directory exists (exit code 0 if found, 1 if not)';
  M.Usage := 'exists <path>';
  Reg.RegisterCommand(M, CmdExists);

  M := Default(TCommandMeta);
  M.Name := 'eol'; M.Category := 'filesystem';
  M.Summary := 'Check or convert line endings (CRLF/LF) across source files';
  M.Usage := 'eol <check|fix> [path] [--ext=.pas|*] [--style=crlf|lf]';
  Reg.RegisterCommand(M, CmdEol);
end;

end.
