unit uCmdDatabase;

{$I ..\AgentWinCLI.inc}

interface

procedure RegisterDatabaseCommands;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.JSON,
  System.Generics.Collections, System.StrUtils, System.Math,
  Data.DB,
  FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Error,
  FireDAC.UI.Intf, FireDAC.Phys.Intf, FireDAC.Stan.Def, FireDAC.Stan.Pool,
  FireDAC.Stan.Async, FireDAC.Phys, FireDAC.ConsoleUI.Wait,
  FireDAC.Comp.Client, FireDAC.DApt, FireDAC.Stan.Param, FireDAC.DatS,
  FireDAC.DApt.Intf, FireDAC.Comp.DataSet, FireDAC.Stan.ExprFuncs,
  {$IFDEF FD_SQLITE}
  FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef, FireDAC.Phys.SQLiteWrapper.Stat,
  {$ENDIF}
  {$IFDEF FD_MSSQL}
  FireDAC.Phys.MSSQL, FireDAC.Phys.MSSQLDef,
  {$ENDIF}
  {$IFDEF FD_PG}
  FireDAC.Phys.PG, FireDAC.Phys.PGDef,
  {$ENDIF}
  {$IFDEF FD_MYSQL}
  FireDAC.Phys.MySQL, FireDAC.Phys.MySQLDef,
  {$ENDIF}
  {$IFDEF FD_FB}
  FireDAC.Phys.FB, FireDAC.Phys.FBDef,
  {$ENDIF}
  {$IFDEF FD_ODBC}
  FireDAC.Phys.ODBC, FireDAC.Phys.ODBCDef,
  {$ENDIF}
  uTypes, uConsole;

var
  GActiveProfile: string = '';

function GetProfilesFilePath: string;
var
  Dir: string;
begin
  Dir := TPath.Combine(TPath.GetHomePath, '.agentwincli');
  if not TDirectory.Exists(Dir) then
    TDirectory.CreateDirectory(Dir);
  Result := TPath.Combine(Dir, 'db_profiles.json');
end;

function LoadProfiles: TJSONObject;
var
  FilePath, Content: string;
  Val: TJSONValue;
begin
  FilePath := GetProfilesFilePath;
  if TFile.Exists(FilePath) then
  begin
    Content := TFile.ReadAllText(FilePath, TEncoding.UTF8);
    Val := TJSONObject.ParseJSONValue(Content);
    if (Val <> nil) and (Val is TJSONObject) then
      Exit(TJSONObject(Val));
    Val.Free;
  end;
  Result := TJSONObject.Create;
end;

procedure SaveProfiles(Profiles: TJSONObject);
begin
  TFile.WriteAllText(GetProfilesFilePath, Profiles.Format(2), TEncoding.UTF8);
end;

function FieldToJsonValue(Field: TField): TJSONValue;
begin
  if Field.IsNull then
    Exit(TJSONNull.Create);

  case Field.DataType of
    ftSmallint, ftInteger, ftWord, ftAutoInc, ftShortint, ftByte:
      Result := TJSONNumber.Create(Field.AsInteger);
    ftLargeint, ftLongWord:
      Result := TJSONNumber.Create(Field.AsLargeInt);
    ftFloat, ftCurrency, ftBCD, ftFMTBcd, ftSingle, ftExtended:
      Result := TJSONNumber.Create(Field.AsFloat);
    ftBoolean:
      Result := TJSONBool.Create(Field.AsBoolean);
  else
    Result := TJSONString.Create(Field.AsString);
  end;
end;

function CsvEscape(const S: string): string;
begin
  if (Pos(',', S) > 0) or (Pos('"', S) > 0) or (Pos(#10, S) > 0) or (Pos(#13, S) > 0) then
    Result := '"' + StringReplace(S, '"', '""', [rfReplaceAll]) + '"'
  else
    Result := S;
end;

function CreateConnectionFromArgs(Ctx: TExecContext; Args: TParsedArgs;
  out ErrMsg: string): TFDConnection;
var
  Conn: TFDConnection;
  SqlitePath, RawConn, ProfileName, DriverId, Database, Server, Port, User, Pass, Extra: string;
  Profiles, ProfObj: TJSONObject;
  Pairs: TArray<string>;
  Pair: string;
  EqPos: Integer;
begin
  ErrMsg := '';
  Conn := TFDConnection.Create(nil);
  try
    Conn.LoginPrompt := False;

    SqlitePath := Args.FlagValue('sqlite', '', '');
    RawConn := Args.FlagValue('conn', '', '');
    ProfileName := Args.FlagValue('profile', 'p', '');
    DriverId := Args.FlagValue('driver', 'd', '');

    if SqlitePath <> '' then
    begin
      var FullDb := Ctx.ResolvePath(SqlitePath);
      var DbDir := ExtractFileDir(FullDb);
      if (DbDir <> '') and not TDirectory.Exists(DbDir) then
        TDirectory.CreateDirectory(DbDir);
      Conn.DriverName := 'SQLite';
      Conn.Params.Values['Database'] := FullDb;
      Conn.Connected := True;
      Exit(Conn);
    end;

    if RawConn <> '' then
    begin
      Pairs := RawConn.Split([';']);
      for Pair in Pairs do
      begin
        EqPos := Pos('=', Pair);
        if EqPos > 1 then
          Conn.Params.Values[Trim(Copy(Pair, 1, EqPos - 1))] := Trim(Copy(Pair, EqPos + 1, MaxInt));
      end;
      Conn.Connected := True;
      Exit(Conn);
    end;

    if (DriverId = '') and (ProfileName = '') then
      ProfileName := GActiveProfile;

    if (ProfileName <> '') and (DriverId = '') then
    begin
      Profiles := LoadProfiles;
      try
        if not Profiles.TryGetValue<TJSONObject>(ProfileName, ProfObj) then
        begin
          ErrMsg := 'Database profile not found: ' + ProfileName;
          Conn.Free;
          Exit(nil);
        end;
        for var JP in ProfObj do
          Conn.Params.Values[JP.JsonString.Value] := JP.JsonValue.Value;
      finally
        Profiles.Free;
      end;
      Conn.Connected := True;
      Exit(Conn);
    end;

    if DriverId = '' then
    begin
      ErrMsg := 'Specify --sqlite=<file>, --profile=<name>, --conn="...", or --driver=<SQLite|MSSQL|PG|MySQL|FB|ODBC> --database=<db>';
      Conn.Free;
      Exit(nil);
    end;

    Conn.Params.Values['DriverID'] := DriverId;
    Database := Args.FlagValue('database', '', '');
    if Database <> '' then
    begin
      if SameText(DriverId, 'SQLite') then
        Database := Ctx.ResolvePath(Database);
      Conn.Params.Values['Database'] := Database;
    end;
    Server := Args.FlagValue('server', '', '');
    if Server <> '' then Conn.Params.Values['Server'] := Server;
    Port := Args.FlagValue('port', '', '');
    if Port <> '' then Conn.Params.Values['Port'] := Port;
    User := Args.FlagValue('user', 'u', '');
    if User <> '' then Conn.Params.Values['User_Name'] := User;
    Pass := Args.FlagValue('password', '', '');
    if Pass <> '' then Conn.Params.Values['Password'] := Pass;

    Extra := Args.FlagValue('params', '', '');
    if Extra <> '' then
    begin
      for Pair in Extra.Split([';']) do
      begin
        EqPos := Pos('=', Pair);
        if EqPos > 1 then
          Conn.Params.Values[Trim(Copy(Pair, 1, EqPos - 1))] := Trim(Copy(Pair, EqPos + 1, MaxInt));
      end;
    end;

    Conn.Connected := True;
    Result := Conn;
  except
    on E: Exception do
    begin
      ErrMsg := 'FireDAC connection failed: ' + E.Message;
      Conn.Free;
      Result := nil;
    end;
  end;
end;

function CmdDbDrivers(Ctx: TExecContext): TCommandResult;
var
  JArr: TJSONArray;
  SB: TStringBuilder;

  procedure AddDriver(const Id, Desc: string);
  var
    J: TJSONObject;
  begin
    J := TJSONObject.Create;
    J.AddPair('driverId', Id);
    J.AddPair('description', Desc);
    JArr.AddElement(J);
    SB.AppendLine(Format('  %-10s %s', [Id, Desc]));
  end;

begin
  JArr := TJSONArray.Create;
  SB := TStringBuilder.Create;
  try
    SB.AppendLine('Compiled FireDAC Drivers:');
    {$IFDEF FD_SQLITE} AddDriver('SQLite', 'SQLite 3 (static embedded engine)'); {$ENDIF}
    {$IFDEF FD_MSSQL}  AddDriver('MSSQL',  'Microsoft SQL Server'); {$ENDIF}
    {$IFDEF FD_PG}     AddDriver('PG',     'PostgreSQL'); {$ENDIF}
    {$IFDEF FD_MYSQL}  AddDriver('MySQL',  'MySQL / MariaDB'); {$ENDIF}
    {$IFDEF FD_FB}     AddDriver('FB',     'Firebird / InterBase'); {$ENDIF}
    {$IFDEF FD_ODBC}   AddDriver('ODBC',   'Generic ODBC Data Sources'); {$ENDIF}
    Result := TCommandResult.Ok(SB.ToString, JArr);
  finally
    SB.Free;
  end;
end;

function CmdDbProfile(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Action, Name: string;
  Profiles, ProfObj: TJSONObject;
  Rows: TList<TArray<string>>;
begin
  Action := LowerCase(Args.Positional(1, 'list'));
  Profiles := LoadProfiles;
  try
    if Action = 'list' then
    begin
      Rows := TList<TArray<string>>.Create;
      try
        for var Pair in Profiles do
        begin
          var PObj := Pair.JsonValue as TJSONObject;
          var Drv := '';
          var Db := '';
          var Srv := '';
          PObj.TryGetValue<string>('DriverID', Drv);
          PObj.TryGetValue<string>('Database', Db);
          PObj.TryGetValue<string>('Server', Srv);
          var ActiveMark := IfThen(SameText(Pair.JsonString.Value, GActiveProfile), '*', '');
          Rows.Add([ActiveMark, Pair.JsonString.Value, Drv, Srv, Db]);
        end;
        Exit(TCommandResult.Ok(
          TConsoleHelper.RenderTable(['ACT', 'PROFILE', 'DRIVER', 'SERVER', 'DATABASE'],
            Rows.ToArray, Ctx.NoColor), Profiles.Clone as TJSONValue));
      finally
        Rows.Free;
      end;
    end
    else if Action = 'add' then
    begin
      Name := Args.Positional(2);
      if Name = '' then
        Exit(TCommandResult.Fail('Usage: db profile add <name> --driver=SQLite --database=app.db [--server=...] [--user=...] [--password=...]'));

      var Drv := Args.FlagValue('driver', 'd', '');
      if Drv = '' then
        Exit(TCommandResult.Fail('Specify --driver=SQLite|MSSQL|PG|MySQL|FB|ODBC'));

      ProfObj := TJSONObject.Create;
      ProfObj.AddPair('DriverID', Drv);
      if Args.HasFlag('database') then ProfObj.AddPair('Database', Args.FlagValue('database'));
      if Args.HasFlag('server') then ProfObj.AddPair('Server', Args.FlagValue('server'));
      if Args.HasFlag('port') then ProfObj.AddPair('Port', Args.FlagValue('port'));
      if Args.HasFlag('user', 'u') then ProfObj.AddPair('User_Name', Args.FlagValue('user', 'u'));
      if Args.HasFlag('password') then ProfObj.AddPair('Password', Args.FlagValue('password'));

      Profiles.RemovePair(Name).Free;
      Profiles.AddPair(Name, ProfObj);
      SaveProfiles(Profiles);
      Exit(TCommandResult.Ok('Saved database profile: ' + Name));
    end
    else if (Action = 'remove') or (Action = 'del') then
    begin
      Name := Args.Positional(2);
      if Name = '' then Exit(TCommandResult.Fail('Usage: db profile remove <name>'));
      var Removed := Profiles.RemovePair(Name);
      if Removed = nil then
        Exit(TCommandResult.Fail('Profile not found: ' + Name));
      Removed.Free;
      SaveProfiles(Profiles);
      if SameText(GActiveProfile, Name) then GActiveProfile := '';
      Exit(TCommandResult.Ok('Removed database profile: ' + Name));
    end;

    Result := TCommandResult.Fail('Usage: db profile <list|add|remove>');
  finally
    Profiles.Free;
  end;
end;

function CmdDb(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Sub, ErrMsg, SqlText, TableName: string;
  Conn: TFDConnection;
  Qry: TFDQuery;
  MetaQry: TFDMetaInfoQuery;
  LimitRows, RowCount, ColIdx: Integer;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail(
      'Usage: db <drivers|profile|use|test|tables|describe|query|exec|export> [args...]' + sLineBreak +
      'Connection flags: --sqlite=<file> | --profile=<name> | --driver=<id> --database=<db> | --conn="..."'));

  Sub := LowerCase(Args.Positional(0));

  if Sub = 'drivers' then
    Exit(CmdDbDrivers(Ctx));

  if Sub = 'profile' then
    Exit(CmdDbProfile(Ctx, Args));

  if Sub = 'use' then
  begin
    var Prof := Args.Positional(1);
    if Prof = '' then
      Exit(TCommandResult.Ok('Active profile: ' + IfThen(GActiveProfile <> '', GActiveProfile, '(none)')));
    GActiveProfile := Prof;
    Exit(TCommandResult.Ok('Active database profile set to: ' + GActiveProfile));
  end;

  Conn := CreateConnectionFromArgs(Ctx, Args, ErrMsg);
  if Conn = nil then
    Exit(TCommandResult.Fail(ErrMsg));

  try
    if Sub = 'test' then
    begin
      var JObj := TJSONObject.Create;
      JObj.AddPair('connected', TJSONBool.Create(Conn.Connected));
      JObj.AddPair('driver', Conn.DriverName);
      JObj.AddPair('database', Conn.Params.Values['Database']);
      JObj.AddPair('serverVersion', IntToStr(Conn.ConnectionMetaDataIntf.ServerVersion));
      Exit(TCommandResult.Ok(Format('Connected OK (%s — %s)',
        [Conn.DriverName, Conn.Params.Values['Database']]), JObj));
    end
    else if Sub = 'tables' then
    begin
      var List := TStringList.Create;
      var JArr := TJSONArray.Create;
      var SB := TStringBuilder.Create;
      try
        Conn.GetTableNames('', Args.FlagValue('schema', '', ''), '', List,
          [osMy, osOther], [tkTable, tkView], True);
        for var T in List do
        begin
          JArr.Add(T);
          SB.AppendLine(T);
        end;
        Exit(TCommandResult.Ok(SB.ToString, JArr));
      finally
        SB.Free;
        List.Free;
      end;
    end
    else if (Sub = 'describe') or (Sub = 'schema') then
    begin
      TableName := Args.Positional(1);
      if TableName = '' then
        Exit(TCommandResult.Fail('Usage: db describe <table> [connection flags]'));

      var PkList := TStringList.Create;
      MetaQry := TFDMetaInfoQuery.Create(nil);
      try
        try
          Conn.GetKeyFieldNames('', '', TableName, '', PkList);
        except
          // Some drivers may not return PK metadata
        end;
        MetaQry.Connection := Conn;
        MetaQry.MetaInfoKind := mkTableFields;
        MetaQry.ObjectName := TableName;
        MetaQry.Open;

        var JArr := TJSONArray.Create;
        var Rows := TList<TArray<string>>.Create;
        try
          while not MetaQry.Eof do
          begin
            var ColName := MetaQry.FieldByName('COLUMN_NAME').AsString;
            var TypeName := MetaQry.FieldByName('COLUMN_TYPENAME').AsString;
            var ColLen := MetaQry.FieldByName('COLUMN_LENGTH').AsInteger;
            var IsPk := PkList.IndexOf(ColName) >= 0;

            var JCol := TJSONObject.Create;
            JCol.AddPair('name', ColName);
            JCol.AddPair('type', TypeName);
            JCol.AddPair('length', TJSONNumber.Create(ColLen));
            JCol.AddPair('primaryKey', TJSONBool.Create(IsPk));
            JArr.AddElement(JCol);
            Rows.Add([ColName, TypeName, IntToStr(ColLen), IfThen(IsPk, 'PK', '')]);
            MetaQry.Next;
          end;
          Exit(TCommandResult.Ok(
            TConsoleHelper.RenderTable(['COLUMN', 'TYPE', 'LENGTH', 'KEY'],
              Rows.ToArray, Ctx.NoColor), JArr));
        finally
          Rows.Free;
        end;
      finally
        MetaQry.Free;
        PkList.Free;
      end;
    end
    else if Sub = 'query' then
    begin
      SqlText := Args.Positional(1, '');
      if (SqlText = '') and Args.HasFlag('file', 'f') then
        SqlText := TFile.ReadAllText(Ctx.ResolvePath(Args.FlagValue('file', 'f')), TEncoding.UTF8);
      if (SqlText = '') and Ctx.HasStdin then
        SqlText := Ctx.StdinText;
      if SqlText = '' then
        Exit(TCommandResult.Fail('Usage: db query "<SQL>" [--limit=200] [connection flags]'));

      LimitRows := Max(1, Args.FlagInt('limit', 'l', 200));
      Qry := TFDQuery.Create(nil);
      try
        Qry.Connection := Conn;
        Qry.FetchOptions.RowsetSize := LimitRows;
        Qry.SQL.Text := SqlText;
        Qry.Open;

        var Headers: TArray<string>;
        SetLength(Headers, Qry.FieldCount);
        for ColIdx := 0 to Qry.FieldCount - 1 do
          Headers[ColIdx] := Qry.Fields[ColIdx].FieldName;

        var JArr := TJSONArray.Create;
        var Rows := TList<TArray<string>>.Create;
        try
          RowCount := 0;
          while (not Qry.Eof) and (RowCount < LimitRows) do
          begin
            var JRow := TJSONObject.Create;
            var RowCells: TArray<string>;
            SetLength(RowCells, Qry.FieldCount);
            for ColIdx := 0 to Qry.FieldCount - 1 do
            begin
              JRow.AddPair(Qry.Fields[ColIdx].FieldName, FieldToJsonValue(Qry.Fields[ColIdx]));
              if Qry.Fields[ColIdx].IsNull then
                RowCells[ColIdx] := 'NULL'
              else
                RowCells[ColIdx] := Qry.Fields[ColIdx].AsString;
            end;
            JArr.AddElement(JRow);
            Rows.Add(RowCells);
            Inc(RowCount);
            Qry.Next;
          end;

          var TableText := TConsoleHelper.RenderTable(Headers, Rows.ToArray, Ctx.NoColor) +
            Format('(%d row(s))', [RowCount]);
          Exit(TCommandResult.Ok(TableText, JArr));
        finally
          Rows.Free;
        end;
      finally
        Qry.Free;
      end;
    end
    else if Sub = 'exec' then
    begin
      SqlText := Args.Positional(1, '');
      if (SqlText = '') and Args.HasFlag('file', 'f') then
        SqlText := TFile.ReadAllText(Ctx.ResolvePath(Args.FlagValue('file', 'f')), TEncoding.UTF8);
      if (SqlText = '') and Ctx.HasStdin then
        SqlText := Ctx.StdinText;
      if SqlText = '' then
        Exit(TCommandResult.Fail('Usage: db exec "<SQL>" [--file=script.sql] [connection flags]'));

      Conn.StartTransaction;
      try
        var Affected := Conn.ExecSQL(SqlText);
        Conn.Commit;
        var JObj := TJSONObject.Create;
        JObj.AddPair('rowsAffected', TJSONNumber.Create(Affected));
        Exit(TCommandResult.Ok(Format('Executed OK (%d row(s) affected)', [Affected]), JObj));
      except
        on E: Exception do
        begin
          if Conn.InTransaction then Conn.Rollback;
          Exit(TCommandResult.Fail('SQL execution error: ' + E.Message));
        end;
      end;
    end
    else if Sub = 'export' then
    begin
      SqlText := Args.Positional(1, '');
      var OutFile := Args.FlagValue('out', 'o', '');
      if (SqlText = '') or (OutFile = '') then
        Exit(TCommandResult.Fail('Usage: db export "<SQL>" --out=file.csv|file.json [connection flags]'));

      var FullOut := Ctx.ResolvePath(OutFile);
      var IsJsonOut := SameText(ExtractFileExt(FullOut), '.json') or
                       SameText(Args.FlagValue('type', '', ''), 'json');

      Qry := TFDQuery.Create(nil);
      try
        Qry.Connection := Conn;
        Qry.SQL.Text := SqlText;
        Qry.Open;

        RowCount := 0;
        if IsJsonOut then
        begin
          var JArr := TJSONArray.Create;
          try
            while not Qry.Eof do
            begin
              var JRow := TJSONObject.Create;
              for ColIdx := 0 to Qry.FieldCount - 1 do
                JRow.AddPair(Qry.Fields[ColIdx].FieldName, FieldToJsonValue(Qry.Fields[ColIdx]));
              JArr.AddElement(JRow);
              Inc(RowCount);
              Qry.Next;
            end;
            TFile.WriteAllText(FullOut, JArr.Format(2), TEncoding.UTF8);
          finally
            JArr.Free;
          end;
        end
        else
        begin
          var SB := TStringBuilder.Create;
          try
            for ColIdx := 0 to Qry.FieldCount - 1 do
            begin
              if ColIdx > 0 then SB.Append(',');
              SB.Append(CsvEscape(Qry.Fields[ColIdx].FieldName));
            end;
            SB.AppendLine;
            while not Qry.Eof do
            begin
              for ColIdx := 0 to Qry.FieldCount - 1 do
              begin
                if ColIdx > 0 then SB.Append(',');
                if not Qry.Fields[ColIdx].IsNull then
                  SB.Append(CsvEscape(Qry.Fields[ColIdx].AsString));
              end;
              SB.AppendLine;
              Inc(RowCount);
              Qry.Next;
            end;
            TFile.WriteAllText(FullOut, SB.ToString, TEncoding.UTF8);
          finally
            SB.Free;
          end;
        end;

        var JObj := TJSONObject.Create;
        JObj.AddPair('exportedTo', FullOut);
        JObj.AddPair('rows', TJSONNumber.Create(RowCount));
        Exit(TCommandResult.Ok(Format('Exported %d row(s) to %s', [RowCount, FullOut]), JObj));
      finally
        Qry.Free;
      end;
    end
    else if Sub = 'views' then
    begin
      var List := TStringList.Create;
      var JArr := TJSONArray.Create;
      var SB := TStringBuilder.Create;
      try
        Conn.GetTableNames('', Args.FlagValue('schema', '', ''), '', List,
          [osMy, osOther], [tkView], True);
        for var V in List do
        begin
          JArr.Add(V);
          SB.AppendLine(V);
        end;
        Exit(TCommandResult.Ok(SB.ToString, JArr));
      finally
        SB.Free;
        List.Free;
      end;
    end
    else if Sub = 'indexes' then
    begin
      TableName := Args.Positional(1);
      if TableName = '' then
        Exit(TCommandResult.Fail('Usage: db indexes <table> [connection flags]'));
      MetaQry := TFDMetaInfoQuery.Create(nil);
      try
        MetaQry.Connection := Conn;
        MetaQry.MetaInfoKind := mkIndexes;
        MetaQry.ObjectName := TableName;
        MetaQry.Open;
        var JArr := TJSONArray.Create;
        var Rows := TList<TArray<string>>.Create;
        try
          while not MetaQry.Eof do
          begin
            var IdxName := MetaQry.FieldByName('INDEX_NAME').AsString;
            var Kind := MetaQry.FieldByName('INDEX_TYPE').AsString;
            var JItem := TJSONObject.Create;
            JItem.AddPair('name', IdxName);
            JItem.AddPair('type', Kind);
            JArr.AddElement(JItem);
            Rows.Add([IdxName, Kind]);
            MetaQry.Next;
          end;
          Exit(TCommandResult.Ok(
            TConsoleHelper.RenderTable(['INDEX', 'TYPE'], Rows.ToArray, Ctx.NoColor), JArr));
        finally
          Rows.Free;
        end;
      finally
        MetaQry.Free;
      end;
    end
    else if (Sub = 'count') or (Sub = 'stats') then
    begin
      TableName := Args.Positional(1, '');
      if (TableName <> '') and (Sub = 'count') then
      begin
        var Cnt: Variant := Conn.ExecSQLScalar('SELECT COUNT(*) FROM ' + TableName);
        var N: Int64 := Cnt;
        var JObj := TJSONObject.Create;
        JObj.AddPair('table', TableName);
        JObj.AddPair('count', TJSONNumber.Create(N));
        Exit(TCommandResult.Ok(Format('%s: %d row(s)', [TableName, N]), JObj));
      end;

      var List := TStringList.Create;
      var JArr := TJSONArray.Create;
      var Rows := TList<TArray<string>>.Create;
      try
        Conn.GetTableNames('', Args.FlagValue('schema', '', ''), '', List,
          [osMy], [tkTable], True);
        for var T in List do
        begin
          var N: Int64 := 0;
          try
            N := Conn.ExecSQLScalar('SELECT COUNT(*) FROM ' + T);
          except
            N := -1;
          end;
          var JItem := TJSONObject.Create;
          JItem.AddPair('table', T);
          JItem.AddPair('rows', TJSONNumber.Create(N));
          JArr.AddElement(JItem);
          Rows.Add([T, IfThen(N >= 0, IntToStr(N), 'err')]);
        end;
        Exit(TCommandResult.Ok(
          TConsoleHelper.RenderTable(['TABLE', 'ROWS'], Rows.ToArray, Ctx.NoColor), JArr));
      finally
        Rows.Free;
        List.Free;
      end;
    end
    else if Sub = 'sample' then
    begin
      TableName := Args.Positional(1);
      if TableName = '' then
        Exit(TCommandResult.Fail('Usage: db sample <table> [--limit=10] [connection flags]'));
      LimitRows := Max(1, Args.FlagInt('limit', 'l', 10));
      Qry := TFDQuery.Create(nil);
      try
        Qry.Connection := Conn;
        Qry.FetchOptions.RowsetSize := LimitRows;
        Qry.SQL.Text := 'SELECT * FROM ' + TableName;
        Qry.Open;

        var Headers: TArray<string>;
        SetLength(Headers, Qry.FieldCount);
        for ColIdx := 0 to Qry.FieldCount - 1 do
          Headers[ColIdx] := Qry.Fields[ColIdx].FieldName;

        var JArr := TJSONArray.Create;
        var Rows := TList<TArray<string>>.Create;
        try
          RowCount := 0;
          while (not Qry.Eof) and (RowCount < LimitRows) do
          begin
            var JRow := TJSONObject.Create;
            var RowCells: TArray<string>;
            SetLength(RowCells, Qry.FieldCount);
            for ColIdx := 0 to Qry.FieldCount - 1 do
            begin
              JRow.AddPair(Qry.Fields[ColIdx].FieldName, FieldToJsonValue(Qry.Fields[ColIdx]));
              RowCells[ColIdx] := IfThen(Qry.Fields[ColIdx].IsNull, 'NULL', Qry.Fields[ColIdx].AsString);
            end;
            JArr.AddElement(JRow);
            Rows.Add(RowCells);
            Inc(RowCount);
            Qry.Next;
          end;
          Exit(TCommandResult.Ok(
            TConsoleHelper.RenderTable(Headers, Rows.ToArray, Ctx.NoColor), JArr));
        finally
          Rows.Free;
        end;
      finally
        Qry.Free;
      end;
    end
    else if Sub = 'dump' then
    begin
      TableName := Args.Positional(1);
      if TableName = '' then
        Exit(TCommandResult.Fail('Usage: db dump <table> [--out=dump.sql] [connection flags]'));

      Qry := TFDQuery.Create(nil);
      var SB := TStringBuilder.Create;
      try
        Qry.Connection := Conn;
        Qry.SQL.Text := 'SELECT * FROM ' + TableName;
        Qry.Open;

        var ColNames := TStringBuilder.Create;
        try
          for ColIdx := 0 to Qry.FieldCount - 1 do
          begin
            if ColIdx > 0 then ColNames.Append(', ');
            ColNames.Append(Qry.Fields[ColIdx].FieldName);
          end;
          var ColList := ColNames.ToString;
          RowCount := 0;
          while not Qry.Eof do
          begin
            SB.Append('INSERT INTO ').Append(TableName).Append(' (').Append(ColList).Append(') VALUES (');
            for ColIdx := 0 to Qry.FieldCount - 1 do
            begin
              if ColIdx > 0 then SB.Append(', ');
              var F := Qry.Fields[ColIdx];
              if F.IsNull then
                SB.Append('NULL')
              else if F.DataType in [ftShortint, ftByte, ftSmallint, ftInteger, ftWord, ftLongWord, ftAutoInc, ftLargeint] then
                SB.Append(F.AsString)
              else if F.DataType in [ftFloat, ftCurrency, ftBCD, ftFMTBcd, ftSingle, ftExtended] then
                SB.Append(FloatToStr(F.AsFloat, TFormatSettings.Invariant))
              else
                SB.Append(QuotedStr(F.AsString));
            end;
            SB.AppendLine(');');
            Inc(RowCount);
            Qry.Next;
          end;
        finally
          ColNames.Free;
        end;

        var OutFile := Args.FlagValue('out', 'o', '');
        if OutFile <> '' then
        begin
          var FullOut := Ctx.ResolvePath(OutFile);
          TFile.WriteAllText(FullOut, SB.ToString, TEncoding.UTF8);
          var JObj := TJSONObject.Create;
          JObj.AddPair('table', TableName);
          JObj.AddPair('rows', TJSONNumber.Create(RowCount));
          JObj.AddPair('file', FullOut);
          Exit(TCommandResult.Ok(Format('Dumped %d INSERT statement(s) to %s', [RowCount, FullOut]), JObj));
        end;
        Exit(TCommandResult.Ok(SB.ToString));
      finally
        SB.Free;
        Qry.Free;
      end;
    end
    else if Sub = 'import' then
    begin
      var InFile := Ctx.ResolvePath(Args.Positional(1, ''));
      TableName := Args.FlagValue('table', 't', '');
      if (InFile = '') or (TableName = '') or not TFile.Exists(InFile) then
        Exit(TCommandResult.Fail('Usage: db import <file.json> --table=<table> [connection flags]'));

      var RawJson := TFile.ReadAllText(InFile, TEncoding.UTF8);
      var JVal := TJSONObject.ParseJSONValue(RawJson);
      if (JVal = nil) or not (JVal is TJSONArray) then
      begin
        JVal.Free;
        Exit(TCommandResult.Fail('Import file must contain a JSON array of row objects'));
      end;

      var Arr := TJSONArray(JVal);
      Qry := TFDQuery.Create(nil);
      try
        Qry.Connection := Conn;
        Conn.StartTransaction;
        try
          RowCount := 0;
          var LastSql := '';
          for var Elem in Arr do
          begin
            if not (Elem is TJSONObject) then Continue;
            var RowObj := TJSONObject(Elem);
            if RowObj.Count = 0 then Continue;

            var Cols := TStringBuilder.Create;
            var Params := TStringBuilder.Create;
            try
              for var I := 0 to RowObj.Count - 1 do
              begin
                if I > 0 then begin Cols.Append(', '); Params.Append(', '); end;
                Cols.Append(RowObj.Pairs[I].JsonString.Value);
                Params.Append(':p' + IntToStr(I));
              end;
              var NewSql := Format('INSERT INTO %s (%s) VALUES (%s)',
                [TableName, Cols.ToString, Params.ToString]);
              if NewSql <> LastSql then
              begin
                Qry.SQL.Text := NewSql;
                LastSql := NewSql;
              end;
              for var I := 0 to RowObj.Count - 1 do
              begin
                var V := RowObj.Pairs[I].JsonValue;
                if V is TJSONNull then
                begin
                  Qry.Params[I].DataType := ftString;
                  Qry.Params[I].Clear;
                end
                else if V is TJSONBool then
                  Qry.Params[I].AsBoolean := TJSONBool(V).AsBoolean
                else if V is TJSONNumber then
                begin
                  var I64: Int64;
                  if TryStrToInt64(V.Value, I64) then
                    Qry.Params[I].AsLargeInt := I64
                  else
                    Qry.Params[I].AsFloat := TJSONNumber(V).AsDouble;
                end
                else
                  Qry.Params[I].AsString := V.Value;
              end;
              Qry.ExecSQL;
              Inc(RowCount);
            finally
              Params.Free;
              Cols.Free;
            end;
          end;
          Conn.Commit;
        except
          on E: Exception do
          begin
            if Conn.InTransaction then Conn.Rollback;
            Exit(TCommandResult.Fail('Import failed: ' + E.Message));
          end;
        end;
        var JObj := TJSONObject.Create;
        JObj.AddPair('table', TableName);
        JObj.AddPair('importedRows', TJSONNumber.Create(RowCount));
        Exit(TCommandResult.Ok(Format('Imported %d row(s) into %s', [RowCount, TableName]), JObj));
      finally
        Qry.Free;
        JVal.Free;
      end;
    end;

    Result := TCommandResult.Fail('Unknown db subcommand: ' + Sub);
  finally
    Conn.Free;
  end;
end;

procedure RegisterDatabaseCommands;
var
  Reg: TCommandRegistry;
  M: TCommandMeta;
begin
  Reg := TCommandRegistry.Instance;

  M := Default(TCommandMeta);
  M.Name := 'db'; M.Category := 'database';
  M.Summary := 'FireDAC database toolkit: profiles, schema, query, exec, stats, dump, import, export';
  M.Usage := 'db <drivers|profile|use|test|tables|views|indexes|describe|count|stats|sample|query|exec|dump|import|export> [args...]';
  M.Examples := [
    'db drivers',
    'db tables --sqlite=app.db --json',
    'db query "SELECT * FROM users LIMIT 10" --sqlite=app.db',
    'db profile add prod --driver=PG --server=localhost --database=mydb --user=postgres',
    'db export "SELECT * FROM orders" --profile=prod --out=orders.csv'
  ];
  M.Params := [
    TCommandParamSpec.Create('subcommand', 'string', 'drivers, profile, use, test, tables, describe, query, exec, export', True),
    TCommandParamSpec.Create('sql', 'string', 'SQL statement or table name'),
    TCommandParamSpec.Create('sqlite', 'string', 'Path to SQLite database file'),
    TCommandParamSpec.Create('profile', 'string', 'Saved connection profile name'),
    TCommandParamSpec.Create('driver', 'string', 'FireDAC DriverID (SQLite, MSSQL, PG, MySQL, FB, ODBC)')
  ];
  Reg.RegisterCommand(M, CmdDb);
end;

end.
