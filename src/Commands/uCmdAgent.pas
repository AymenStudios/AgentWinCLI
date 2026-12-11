unit uCmdAgent;

{$I ..\AgentWinCLI.inc}

interface

procedure RegisterAgentCommands;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.JSON,
  System.Generics.Collections, System.StrUtils, System.Math,
  Data.DB,
  FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Error,
  FireDAC.UI.Intf, FireDAC.Phys.Intf, FireDAC.Stan.Def, FireDAC.Stan.Pool,
  FireDAC.Stan.Async, FireDAC.Phys, FireDAC.ConsoleUI.Wait,
  FireDAC.Comp.Client, FireDAC.DApt, FireDAC.Stan.Param,
  {$IFDEF FD_SQLITE}
  FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef, FireDAC.Phys.SQLiteWrapper.Stat,
  {$ENDIF}
  uTypes, uConsole;

function GetBrainDbPath(Ctx: TExecContext; Args: TParsedArgs): string;
var
  Custom, Dir: string;
begin
  Custom := Args.FlagValue('brain', '', '');
  if Custom = '' then Custom := Ctx.GetVar('AWCLI_BRAIN_DB');
  if Custom <> '' then
  begin
    Result := Ctx.ResolvePath(Custom);
    Dir := ExtractFileDir(Result);
    if (Dir <> '') and not TDirectory.Exists(Dir) then
      TDirectory.CreateDirectory(Dir);
    Exit;
  end;

  Dir := TPath.Combine(TPath.GetHomePath, '.agentwincli');
  if not TDirectory.Exists(Dir) then
    TDirectory.CreateDirectory(Dir);
  Result := TPath.Combine(Dir, 'agent_brain.db');
end;

var
  GInitializedBrainDbs: TDictionary<string, Boolean>;

function OpenBrainConnection(Ctx: TExecContext; Args: TParsedArgs): TFDConnection;
var
  DbPath, NormPath: string;
begin
  DbPath := GetBrainDbPath(Ctx, Args);
  NormPath := LowerCase(TPath.GetFullPath(DbPath));
  Result := TFDConnection.Create(nil);
  try
    Result.LoginPrompt := False;
    Result.DriverName := 'SQLite';
    Result.Params.Values['Database'] := DbPath;
    Result.Params.Values['LockingMode'] := 'Normal';
    Result.Params.Values['JournalMode'] := 'WAL';
    Result.Params.Values['BusyTimeout'] := '5000';
    Result.Connected := True;

    if GInitializedBrainDbs = nil then
      GInitializedBrainDbs := TDictionary<string, Boolean>.Create;

    if not GInitializedBrainDbs.ContainsKey(NormPath) then
    begin
      Result.ExecSQL(
        'CREATE TABLE IF NOT EXISTS memories (' +
        '  id INTEGER PRIMARY KEY AUTOINCREMENT,' +
        '  namespace TEXT NOT NULL DEFAULT ''default'',' +
        '  key TEXT NOT NULL,' +
        '  content TEXT NOT NULL,' +
        '  tags TEXT NOT NULL DEFAULT '''',' +
        '  importance INTEGER NOT NULL DEFAULT 5,' +
        '  access_count INTEGER NOT NULL DEFAULT 0,' +
        '  created_at TEXT NOT NULL,' +
        '  updated_at TEXT NOT NULL,' +
        '  UNIQUE(namespace, key)' +
        ');');
      Result.ExecSQL('CREATE INDEX IF NOT EXISTS idx_mem_ns ON memories(namespace);');

      Result.ExecSQL(
        'CREATE TABLE IF NOT EXISTS knowledge (' +
        '  id INTEGER PRIMARY KEY AUTOINCREMENT,' +
        '  topic TEXT NOT NULL DEFAULT ''general'',' +
        '  title TEXT NOT NULL,' +
        '  body TEXT NOT NULL,' +
        '  source TEXT NOT NULL DEFAULT '''',' +
        '  tags TEXT NOT NULL DEFAULT '''',' +
        '  created_at TEXT NOT NULL' +
        ');');
      Result.ExecSQL('CREATE INDEX IF NOT EXISTS idx_kb_topic ON knowledge(topic);');

      Result.ExecSQL(
        'CREATE TABLE IF NOT EXISTS tasks (' +
        '  id INTEGER PRIMARY KEY AUTOINCREMENT,' +
        '  project TEXT NOT NULL DEFAULT ''default'',' +
        '  title TEXT NOT NULL,' +
        '  status TEXT NOT NULL DEFAULT ''todo'',' +
        '  priority TEXT NOT NULL DEFAULT ''med'',' +
        '  notes TEXT NOT NULL DEFAULT '''',' +
        '  created_at TEXT NOT NULL,' +
        '  updated_at TEXT NOT NULL' +
        ');');

      Result.ExecSQL(
        'CREATE TABLE IF NOT EXISTS events (' +
        '  id INTEGER PRIMARY KEY AUTOINCREMENT,' +
        '  session_id TEXT NOT NULL DEFAULT ''default'',' +
        '  kind TEXT NOT NULL DEFAULT ''note'',' +
        '  content TEXT NOT NULL,' +
        '  created_at TEXT NOT NULL' +
        ');');
      GInitializedBrainDbs.AddOrSetValue(NormPath, True);
    end;
  except
    Result.Free;
    raise;
  end;
end;

{ --- 1. mem: Persistent AI Long-Term Memory --- }

function CmdMem(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Action, Ns, NowIso: string;
  Conn: TFDConnection;
  Qry: TFDQuery;
begin
  Action := LowerCase(Args.Positional(0, 'list'));
  Ns := Args.FlagValue('ns', '', 'default');
  NowIso := IsoTimestamp(Now);

  Conn := OpenBrainConnection(Ctx, Args);
  Qry := TFDQuery.Create(nil);
  try
    Qry.Connection := Conn;

    if Action = 'put' then
    begin
      var Key := Args.Positional(1, '');
      var Content := Args.FlagValue('content', 'c', '');
      if (Content = '') and (Args.Count >= 3) then
        Content := string.Join(' ', Args.PositionalsFrom(2));
      if (Content = '') and Ctx.HasStdin then
        Content := Ctx.StdinText;
      if (Key = '') or (Content = '') then
        Exit(TCommandResult.Fail('Usage: mem put <key> <content> [--ns=default] [--tags=a,b] [--importance=5]'));

      var Tags := Args.FlagValue('tags', 't', '');
      var Imp := EnsureRange(Args.FlagInt('importance', '', 5), 1, 10);

      Qry.SQL.Text :=
        'INSERT INTO memories (namespace, key, content, tags, importance, created_at, updated_at) ' +
        'VALUES (:ns, :k, :c, :tags, :imp, :now, :now) ' +
        'ON CONFLICT(namespace, key) DO UPDATE SET ' +
        '  content=excluded.content, tags=excluded.tags, importance=excluded.importance, updated_at=excluded.updated_at';
      Qry.ParamByName('ns').AsString := Ns;
      Qry.ParamByName('k').AsString := Key;
      Qry.ParamByName('c').AsString := Content;
      Qry.ParamByName('tags').AsString := Tags;
      Qry.ParamByName('imp').AsInteger := Imp;
      Qry.ParamByName('now').AsString := NowIso;
      Qry.ExecSQL;

      var JObj := TJSONObject.Create;
      JObj.AddPair('namespace', Ns);
      JObj.AddPair('key', Key);
      JObj.AddPair('importance', TJSONNumber.Create(Imp));
      Exit(TCommandResult.Ok(Format('Stored memory [%s:%s]', [Ns, Key]), JObj));
    end
    else if Action = 'get' then
    begin
      var Key := Args.Positional(1, '');
      if Key = '' then Exit(TCommandResult.Fail('Usage: mem get <key> [--ns=default]'));

      Qry.SQL.Text := 'SELECT * FROM memories WHERE namespace=:ns AND key=:k';
      Qry.ParamByName('ns').AsString := Ns;
      Qry.ParamByName('k').AsString := Key;
      Qry.Open;
      if Qry.IsEmpty then
        Exit(TCommandResult.Fail(Format('Memory not found: [%s:%s]', [Ns, Key])));

      Conn.ExecSQL('UPDATE memories SET access_count = access_count + 1 WHERE id = :id',
        [Qry.FieldByName('id').AsInteger]);

      var JObj := TJSONObject.Create;
      JObj.AddPair('id', TJSONNumber.Create(Qry.FieldByName('id').AsInteger));
      JObj.AddPair('namespace', Qry.FieldByName('namespace').AsString);
      JObj.AddPair('key', Qry.FieldByName('key').AsString);
      JObj.AddPair('content', Qry.FieldByName('content').AsString);
      JObj.AddPair('tags', Qry.FieldByName('tags').AsString);
      JObj.AddPair('importance', TJSONNumber.Create(Qry.FieldByName('importance').AsInteger));
      JObj.AddPair('updatedAt', Qry.FieldByName('updated_at').AsString);
      Exit(TCommandResult.Ok(Qry.FieldByName('content').AsString, JObj));
    end
    else if (Action = 'search') or (Action = 'list') then
    begin
      var QueryStr := IfThen(Action = 'search', Args.Positional(1, ''), '');
      var TagFilter := Args.FlagValue('tag', '', '');
      var Limit := Max(1, Args.FlagInt('limit', 'l', 50));

      var Sql := 'SELECT id, namespace, key, content, tags, importance, updated_at FROM memories WHERE 1=1';
      if not SameText(Ns, '*') then
        Sql := Sql + ' AND namespace = :ns';
      if QueryStr <> '' then
        Sql := Sql + ' AND (key LIKE :q OR content LIKE :q OR tags LIKE :q)';
      if TagFilter <> '' then
        Sql := Sql + ' AND tags LIKE :tag';
      Sql := Sql + ' ORDER BY importance DESC, updated_at DESC LIMIT ' + IntToStr(Limit);

      Qry.SQL.Text := Sql;
      if not SameText(Ns, '*') then Qry.ParamByName('ns').AsString := Ns;
      if QueryStr <> '' then Qry.ParamByName('q').AsString := '%' + QueryStr + '%';
      if TagFilter <> '' then Qry.ParamByName('tag').AsString := '%' + TagFilter + '%';
      Qry.Open;

      var JArr := TJSONArray.Create;
      var Rows := TList<TArray<string>>.Create;
      try
        while not Qry.Eof do
        begin
          var JItem := TJSONObject.Create;
          JItem.AddPair('id', TJSONNumber.Create(Qry.FieldByName('id').AsInteger));
          JItem.AddPair('namespace', Qry.FieldByName('namespace').AsString);
          JItem.AddPair('key', Qry.FieldByName('key').AsString);
          JItem.AddPair('content', Qry.FieldByName('content').AsString);
          JItem.AddPair('tags', Qry.FieldByName('tags').AsString);
          JItem.AddPair('importance', TJSONNumber.Create(Qry.FieldByName('importance').AsInteger));
          JItem.AddPair('updatedAt', Qry.FieldByName('updated_at').AsString);
          JArr.AddElement(JItem);

          var Preview := StringReplace(Qry.FieldByName('content').AsString, sLineBreak, ' ', [rfReplaceAll]);
          if Length(Preview) > 65 then Preview := Copy(Preview, 1, 62) + '...';
          Rows.Add([
            IntToStr(Qry.FieldByName('importance').AsInteger),
            Qry.FieldByName('namespace').AsString,
            Qry.FieldByName('key').AsString,
            Qry.FieldByName('tags').AsString,
            Preview
          ]);
          Qry.Next;
        end;
        Exit(TCommandResult.Ok(
          TConsoleHelper.RenderTable(['IMP', 'NS', 'KEY', 'TAGS', 'CONTENT'],
            Rows.ToArray, Ctx.NoColor), JArr));
      finally
        Rows.Free;
      end;
    end
    else if (Action = 'del') or (Action = 'forget') then
    begin
      var Key := Args.Positional(1, '');
      if Key = '' then Exit(TCommandResult.Fail('Usage: mem del <key> [--ns=default]'));
      var Affected := Conn.ExecSQL('DELETE FROM memories WHERE namespace=:ns AND key=:k', [Ns, Key]);
      if Affected = 0 then
        Exit(TCommandResult.Fail('Memory not found: ' + Key));
      Exit(TCommandResult.Ok(Format('Deleted memory [%s:%s]', [Ns, Key])));
    end
    else if Action = 'export' then
    begin
      var OutPath := Ctx.ResolvePath(Args.FlagValue('out', 'o', 'memories.json'));
      Qry.SQL.Text := 'SELECT * FROM memories ORDER BY namespace, importance DESC';
      Qry.Open;
      var JArr := TJSONArray.Create;
      try
        while not Qry.Eof do
        begin
          var JItem := TJSONObject.Create;
          JItem.AddPair('namespace', Qry.FieldByName('namespace').AsString);
          JItem.AddPair('key', Qry.FieldByName('key').AsString);
          JItem.AddPair('content', Qry.FieldByName('content').AsString);
          JItem.AddPair('tags', Qry.FieldByName('tags').AsString);
          JItem.AddPair('importance', TJSONNumber.Create(Qry.FieldByName('importance').AsInteger));
          JArr.AddElement(JItem);
          Qry.Next;
        end;
        TFile.WriteAllText(OutPath, JArr.Format(2), TEncoding.UTF8);
        Exit(TCommandResult.Ok(Format('Exported %d memories to %s', [JArr.Count, OutPath])));
      finally
        JArr.Free;
      end;
    end;

    Result := TCommandResult.Fail('Usage: mem <put|get|search|list|del|export> [args...]');
  finally
    Qry.Free;
    Conn.Free;
  end;
end;

{ --- 2. task: Persistent AI Task Board --- }

function CmdTask(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Action, Proj, NowIso: string;
  Conn: TFDConnection;
  Qry: TFDQuery;
begin
  Action := LowerCase(Args.Positional(0, 'list'));
  Proj := Args.FlagValue('project', 'p', 'default');
  NowIso := IsoTimestamp(Now);

  Conn := OpenBrainConnection(Ctx, Args);
  Qry := TFDQuery.Create(nil);
  try
    Qry.Connection := Conn;

    if Action = 'add' then
    begin
      var Title := string.Join(' ', Args.PositionalsFrom(1));
      if Title = '' then Exit(TCommandResult.Fail('Usage: task add <title> [--project=default] [--priority=high|med|low] [--notes="..."]'));
      var Prio := LowerCase(Args.FlagValue('priority', '', 'med'));
      var Notes := Args.FlagValue('notes', '', '');

      Qry.SQL.Text :=
        'INSERT INTO tasks (project, title, status, priority, notes, created_at, updated_at) ' +
        'VALUES (:p, :t, ''todo'', :pr, :n, :now, :now)';
      Qry.ParamByName('p').AsString := Proj;
      Qry.ParamByName('t').AsString := Title;
      Qry.ParamByName('pr').AsString := Prio;
      Qry.ParamByName('n').AsString := Notes;
      Qry.ParamByName('now').AsString := NowIso;
      Qry.ExecSQL;

      var NewId: Int64 := Conn.ExecSQLScalar('SELECT last_insert_rowid()');
      var JObj := TJSONObject.Create;
      JObj.AddPair('id', TJSONNumber.Create(NewId));
      JObj.AddPair('project', Proj);
      JObj.AddPair('title', Title);
      JObj.AddPair('status', 'todo');
      Exit(TCommandResult.Ok(Format('Added task #%d: %s', [NewId, Title]), JObj));
    end
    else if Action = 'list' then
    begin
      var StatusFilter := LowerCase(Args.FlagValue('status', 's', ''));
      var Sql := 'SELECT * FROM tasks WHERE 1=1';
      if not SameText(Proj, '*') then Sql := Sql + ' AND project = :p';
      if StatusFilter <> '' then Sql := Sql + ' AND status = :s';
      Sql := Sql + ' ORDER BY CASE status WHEN ''in_progress'' THEN 1 WHEN ''todo'' THEN 2 WHEN ''blocked'' THEN 3 ELSE 4 END, id DESC';

      Qry.SQL.Text := Sql;
      if not SameText(Proj, '*') then Qry.ParamByName('p').AsString := Proj;
      if StatusFilter <> '' then Qry.ParamByName('s').AsString := StatusFilter;
      Qry.Open;

      var JArr := TJSONArray.Create;
      var Rows := TList<TArray<string>>.Create;
      try
        while not Qry.Eof do
        begin
          var JItem := TJSONObject.Create;
          JItem.AddPair('id', TJSONNumber.Create(Qry.FieldByName('id').AsInteger));
          JItem.AddPair('project', Qry.FieldByName('project').AsString);
          JItem.AddPair('status', Qry.FieldByName('status').AsString);
          JItem.AddPair('priority', Qry.FieldByName('priority').AsString);
          JItem.AddPair('title', Qry.FieldByName('title').AsString);
          JItem.AddPair('notes', Qry.FieldByName('notes').AsString);
          JArr.AddElement(JItem);
          Rows.Add([
            '#' + IntToStr(Qry.FieldByName('id').AsInteger),
            UpperCase(Qry.FieldByName('status').AsString),
            UpperCase(Qry.FieldByName('priority').AsString),
            Qry.FieldByName('title').AsString
          ]);
          Qry.Next;
        end;
        Exit(TCommandResult.Ok(
          TConsoleHelper.RenderTable(['ID', 'STATUS', 'PRIO', 'TITLE'],
            Rows.ToArray, Ctx.NoColor), JArr));
      finally
        Rows.Free;
      end;
    end
    else if (Action = 'done') or (Action = 'update') then
    begin
      var Id := StrToIntDef(Args.Positional(1, ''), 0);
      if Id <= 0 then Exit(TCommandResult.Fail('Usage: task done <id>  OR  task update <id> --status=in_progress|done|blocked|todo'));
      var NewStatus := IfThen(Action = 'done', 'done', LowerCase(Args.FlagValue('status', 's', 'in_progress')));
      var Notes := Args.FlagValue('notes', '', '');
      if Notes <> '' then
        Conn.ExecSQL('UPDATE tasks SET status=:s, notes=:n, updated_at=:now WHERE id=:id',
          [NewStatus, Notes, NowIso, Id])
      else
        Conn.ExecSQL('UPDATE tasks SET status=:s, updated_at=:now WHERE id=:id',
          [NewStatus, NowIso, Id]);
      Exit(TCommandResult.Ok(Format('Task #%d -> %s', [Id, NewStatus])));
    end
    else if Action = 'del' then
    begin
      var Id := StrToIntDef(Args.Positional(1, ''), 0);
      if Id <= 0 then Exit(TCommandResult.Fail('Usage: task del <id>'));
      Conn.ExecSQL('DELETE FROM tasks WHERE id=:id', [Id]);
      Exit(TCommandResult.Ok(Format('Deleted task #%d', [Id])));
    end;

    Result := TCommandResult.Fail('Usage: task <add|list|update|done|del> [args...]');
  finally
    Qry.Free;
    Conn.Free;
  end;
end;

{ --- 3. kb: Structured Knowledge Base --- }

function CmdKb(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Action, NowIso: string;
  Conn: TFDConnection;
  Qry: TFDQuery;
begin
  Action := LowerCase(Args.Positional(0, 'list'));
  NowIso := IsoTimestamp(Now);

  Conn := OpenBrainConnection(Ctx, Args);
  Qry := TFDQuery.Create(nil);
  try
    Qry.Connection := Conn;

    if Action = 'add' then
    begin
      var Topic := Args.Positional(1, 'general');
      var Title := Args.Positional(2, '');
      var Body := Args.FlagValue('body', 'b', '');
      if (Body = '') and Ctx.HasStdin then Body := Ctx.StdinText;
      if (Title = '') or (Body = '') then
        Exit(TCommandResult.Fail('Usage: kb add <topic> <title> --body="..." [--source=...] [--tags=...]'));

      Qry.SQL.Text :=
        'INSERT INTO knowledge (topic, title, body, source, tags, created_at) ' +
        'VALUES (:tp, :ti, :bd, :src, :tg, :now)';
      Qry.ParamByName('tp').AsString := Topic;
      Qry.ParamByName('ti').AsString := Title;
      Qry.ParamByName('bd').AsString := Body;
      Qry.ParamByName('src').AsString := Args.FlagValue('source', '', '');
      Qry.ParamByName('tg').AsString := Args.FlagValue('tags', '', '');
      Qry.ParamByName('now').AsString := NowIso;
      Qry.ExecSQL;

      var NewId: Int64 := Conn.ExecSQLScalar('SELECT last_insert_rowid()');
      var JObj := TJSONObject.Create;
      JObj.AddPair('id', TJSONNumber.Create(NewId));
      JObj.AddPair('topic', Topic);
      JObj.AddPair('title', Title);
      Exit(TCommandResult.Ok(Format('Added KB #%d [%s] %s', [NewId, Topic, Title]), JObj));
    end
    else if (Action = 'search') or (Action = 'list') then
    begin
      var QStr := IfThen(Action = 'search', Args.Positional(1, ''), '');
      var TopicFilter := Args.FlagValue('topic', '', '');
      var Sql := 'SELECT * FROM knowledge WHERE 1=1';
      if TopicFilter <> '' then Sql := Sql + ' AND topic = :tp';
      if QStr <> '' then Sql := Sql + ' AND (title LIKE :q OR body LIKE :q OR tags LIKE :q)';
      Sql := Sql + ' ORDER BY id DESC LIMIT 50';
      Qry.SQL.Text := Sql;
      if TopicFilter <> '' then Qry.ParamByName('tp').AsString := TopicFilter;
      if QStr <> '' then Qry.ParamByName('q').AsString := '%' + QStr + '%';
      Qry.Open;

      var JArr := TJSONArray.Create;
      var Rows := TList<TArray<string>>.Create;
      try
        while not Qry.Eof do
        begin
          var JItem := TJSONObject.Create;
          JItem.AddPair('id', TJSONNumber.Create(Qry.FieldByName('id').AsInteger));
          JItem.AddPair('topic', Qry.FieldByName('topic').AsString);
          JItem.AddPair('title', Qry.FieldByName('title').AsString);
          JItem.AddPair('body', Qry.FieldByName('body').AsString);
          JItem.AddPair('source', Qry.FieldByName('source').AsString);
          JItem.AddPair('tags', Qry.FieldByName('tags').AsString);
          JArr.AddElement(JItem);
          Rows.Add([
            '#' + IntToStr(Qry.FieldByName('id').AsInteger),
            Qry.FieldByName('topic').AsString,
            Qry.FieldByName('title').AsString,
            Qry.FieldByName('tags').AsString
          ]);
          Qry.Next;
        end;
        Exit(TCommandResult.Ok(
          TConsoleHelper.RenderTable(['ID', 'TOPIC', 'TITLE', 'TAGS'],
            Rows.ToArray, Ctx.NoColor), JArr));
      finally
        Rows.Free;
      end;
    end
    else if Action = 'get' then
    begin
      var Id := StrToIntDef(Args.Positional(1, ''), 0);
      Qry.SQL.Text := 'SELECT * FROM knowledge WHERE id=:id';
      Qry.ParamByName('id').AsInteger := Id;
      Qry.Open;
      if Qry.IsEmpty then Exit(TCommandResult.Fail('KB entry not found: #' + IntToStr(Id)));
      var JObj := TJSONObject.Create;
      JObj.AddPair('id', TJSONNumber.Create(Id));
      JObj.AddPair('topic', Qry.FieldByName('topic').AsString);
      JObj.AddPair('title', Qry.FieldByName('title').AsString);
      JObj.AddPair('body', Qry.FieldByName('body').AsString);
      Exit(TCommandResult.Ok(Qry.FieldByName('title').AsString + sLineBreak + Qry.FieldByName('body').AsString, JObj));
    end
    else if Action = 'del' then
    begin
      var Id := StrToIntDef(Args.Positional(1, ''), 0);
      Conn.ExecSQL('DELETE FROM knowledge WHERE id=:id', [Id]);
      Exit(TCommandResult.Ok('Deleted KB #' + IntToStr(Id)));
    end;

    Result := TCommandResult.Fail('Usage: kb <add|search|list|get|del> [args...]');
  finally
    Qry.Free;
    Conn.Free;
  end;
end;

{ --- 4. agent: Brain Status, Episodic Log, and Prompt Context Pack --- }

function CmdAgent(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Action, NowIso: string;
  Conn: TFDConnection;
  Qry: TFDQuery;
begin
  Action := LowerCase(Args.Positional(0, 'status'));
  NowIso := IsoTimestamp(Now);

  Conn := OpenBrainConnection(Ctx, Args);
  Qry := TFDQuery.Create(nil);
  try
    Qry.Connection := Conn;

    if Action = 'status' then
    begin
      var MemCnt: Int64 := Conn.ExecSQLScalar('SELECT COUNT(*) FROM memories');
      var KbCnt: Int64 := Conn.ExecSQLScalar('SELECT COUNT(*) FROM knowledge');
      var TaskOpen: Int64 := Conn.ExecSQLScalar('SELECT COUNT(*) FROM tasks WHERE status <> ''done''');
      var EvCnt: Int64 := Conn.ExecSQLScalar('SELECT COUNT(*) FROM events');
      var DbPath := GetBrainDbPath(Ctx, Args);

      var JObj := TJSONObject.Create;
      JObj.AddPair('brainDb', DbPath);
      JObj.AddPair('memories', TJSONNumber.Create(MemCnt));
      JObj.AddPair('knowledge', TJSONNumber.Create(KbCnt));
      JObj.AddPair('openTasks', TJSONNumber.Create(TaskOpen));
      JObj.AddPair('events', TJSONNumber.Create(EvCnt));
      Exit(TCommandResult.Ok(
        Format('Agent Brain DB: %s' + sLineBreak +
               '  Memories:   %d' + sLineBreak +
               '  Knowledge:  %d' + sLineBreak +
               '  Open Tasks: %d' + sLineBreak +
               '  Events:     %d', [DbPath, MemCnt, KbCnt, TaskOpen, EvCnt]), JObj));
    end
    else if Action = 'log' then
    begin
      var Kind := Args.Positional(1, 'note');
      var Content := string.Join(' ', Args.PositionalsFrom(2));
      if Content = '' then Exit(TCommandResult.Fail('Usage: agent log <kind> <message> [--session=default]'));
      var Sess := Args.FlagValue('session', 's', 'default');
      Conn.ExecSQL('INSERT INTO events (session_id, kind, content, created_at) VALUES (:s, :k, :c, :now)',
        [Sess, Kind, Content, NowIso]);
      Exit(TCommandResult.Ok(Format('Logged [%s/%s]: %s', [Sess, Kind, Content])));
    end
    else if Action = 'history' then
    begin
      var Sess := Args.FlagValue('session', 's', 'default');
      var Limit := Max(1, Args.FlagInt('limit', 'l', 30));
      Qry.SQL.Text := 'SELECT * FROM events WHERE session_id=:s ORDER BY id DESC LIMIT ' + IntToStr(Limit);
      Qry.ParamByName('s').AsString := Sess;
      Qry.Open;

      var JArr := TJSONArray.Create;
      var Rows := TList<TArray<string>>.Create;
      try
        while not Qry.Eof do
        begin
          var JItem := TJSONObject.Create;
          JItem.AddPair('id', TJSONNumber.Create(Qry.FieldByName('id').AsInteger));
          JItem.AddPair('kind', Qry.FieldByName('kind').AsString);
          JItem.AddPair('content', Qry.FieldByName('content').AsString);
          JItem.AddPair('createdAt', Qry.FieldByName('created_at').AsString);
          JArr.AddElement(JItem);
          Rows.Add([Qry.FieldByName('created_at').AsString, Qry.FieldByName('kind').AsString, Qry.FieldByName('content').AsString]);
          Qry.Next;
        end;
        Exit(TCommandResult.Ok(
          TConsoleHelper.RenderTable(['TIME', 'KIND', 'CONTENT'], Rows.ToArray, Ctx.NoColor), JArr));
      finally
        Rows.Free;
      end;
    end
    else if Action = 'context' then
    begin
      var Ns := Args.FlagValue('ns', '', 'default');
      var Proj := Args.FlagValue('project', 'p', 'default');
      var JRoot := TJSONObject.Create;
      var SB := TStringBuilder.Create;
      try
        SB.AppendLine('# Agent Context Pack');
        SB.AppendLine;

        // Top memories
        Qry.SQL.Text := 'SELECT key, content, importance FROM memories WHERE namespace=:ns ORDER BY importance DESC, updated_at DESC LIMIT 15';
        Qry.ParamByName('ns').AsString := Ns;
        Qry.Open;
        var MemArr := TJSONArray.Create;
        SB.AppendLine('## Memories (' + Ns + ')');
        while not Qry.Eof do
        begin
          var M := TJSONObject.Create;
          M.AddPair('key', Qry.FieldByName('key').AsString);
          M.AddPair('content', Qry.FieldByName('content').AsString);
          M.AddPair('importance', TJSONNumber.Create(Qry.FieldByName('importance').AsInteger));
          MemArr.AddElement(M);
          SB.AppendLine(Format('- **%s** (imp %d): %s',
            [Qry.FieldByName('key').AsString, Qry.FieldByName('importance').AsInteger, Qry.FieldByName('content').AsString]));
          Qry.Next;
        end;
        JRoot.AddPair('memories', MemArr);
        Qry.Close;

        // Open tasks
        Qry.SQL.Text := 'SELECT id, status, priority, title FROM tasks WHERE project=:p AND status <> ''done'' ORDER BY id DESC LIMIT 15';
        Qry.ParamByName('p').AsString := Proj;
        Qry.Open;
        var TaskArr := TJSONArray.Create;
        SB.AppendLine;
        SB.AppendLine('## Open Tasks (' + Proj + ')');
        while not Qry.Eof do
        begin
          var T := TJSONObject.Create;
          T.AddPair('id', TJSONNumber.Create(Qry.FieldByName('id').AsInteger));
          T.AddPair('status', Qry.FieldByName('status').AsString);
          T.AddPair('priority', Qry.FieldByName('priority').AsString);
          T.AddPair('title', Qry.FieldByName('title').AsString);
          TaskArr.AddElement(T);
          SB.AppendLine(Format('- [#%d %s/%s] %s',
            [Qry.FieldByName('id').AsInteger, Qry.FieldByName('status').AsString,
             Qry.FieldByName('priority').AsString, Qry.FieldByName('title').AsString]));
          Qry.Next;
        end;
        JRoot.AddPair('openTasks', TaskArr);

        Exit(TCommandResult.Ok(SB.ToString, JRoot));
      finally
        SB.Free;
      end;
    end;

    Result := TCommandResult.Fail('Usage: agent <status|log|history|context> [args...]');
  finally
    Qry.Free;
    Conn.Free;
  end;
end;

procedure RegisterAgentCommands;
var
  Reg: TCommandRegistry;
  M: TCommandMeta;
begin
  Reg := TCommandRegistry.Instance;

  M := Default(TCommandMeta);
  M.Name := 'mem'; M.Category := 'ai-agent';
  M.Summary := 'Persistent FireDAC AI memory store (put, get, search, list, del, export)';
  M.Usage := 'mem <put|get|search|list|del|export> [args...] [--ns=default] [--tags=a,b] [--importance=5]';
  Reg.RegisterCommand(M, CmdMem);

  M := Default(TCommandMeta);
  M.Name := 'task'; M.Category := 'ai-agent';
  M.Summary := 'Persistent FireDAC AI task board (add, list, update, done, del)';
  M.Usage := 'task <add|list|update|done|del> [args...] [--project=default] [--status=...] [--priority=...]';
  Reg.RegisterCommand(M, CmdTask);

  M := Default(TCommandMeta);
  M.Name := 'kb'; M.Category := 'ai-agent';
  M.Summary := 'Persistent FireDAC knowledge base for docs, snippets, and project facts';
  M.Usage := 'kb <add|search|list|get|del> [args...] [--topic=...] [--body="..."]';
  Reg.RegisterCommand(M, CmdKb);

  M := Default(TCommandMeta);
  M.Name := 'agent'; M.Category := 'ai-agent';
  M.Summary := 'AI Agent Brain status, episodic event log, and LLM prompt context pack';
  M.Usage := 'agent <status|log|history|context> [args...]';
  Reg.RegisterCommand(M, CmdAgent);
end;

initialization

finalization
  FreeAndNil(GInitializedBrainDbs);

end.
