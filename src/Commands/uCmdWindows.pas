unit uCmdWindows;

interface

procedure RegisterWindowsCommands;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.JSON,
  System.Generics.Collections, System.StrUtils, System.Win.Registry,
  System.Net.HttpClient, System.Net.URLClient, System.NetConsts, System.NetEncoding, System.Hash,
  Winapi.Windows, Winapi.WinSvc, Winapi.Winsock2, Winapi.ShellAPI,
  uTypes, uConsole, uShell;

{ --- Registry Helpers --- }

function ParseRegistryRoot(const FullPath: string; out RootKey: HKEY; out SubKey: string): Boolean;
var
  SlashPos: Integer;
  Hive: string;
begin
  SlashPos := Pos('\', FullPath);
  if SlashPos = 0 then
  begin
    Hive := UpperCase(FullPath);
    SubKey := '';
  end
  else
  begin
    Hive := UpperCase(Copy(FullPath, 1, SlashPos - 1));
    SubKey := Copy(FullPath, SlashPos + 1, MaxInt);
  end;

  if (Hive = 'HKCU') or (Hive = 'HKEY_CURRENT_USER') then RootKey := HKEY_CURRENT_USER
  else if (Hive = 'HKLM') or (Hive = 'HKEY_LOCAL_MACHINE') then RootKey := HKEY_LOCAL_MACHINE
  else if (Hive = 'HKCR') or (Hive = 'HKEY_CLASSES_ROOT') then RootKey := HKEY_CLASSES_ROOT
  else if (Hive = 'HKU') or (Hive = 'HKEY_USERS') then RootKey := HKEY_USERS
  else Exit(False);

  Result := True;
end;

function CmdReg(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Action, KeyPath, ValName, ValData, ValType, SubKey: string;
  RootKey: HKEY;
  Reg: TRegistry;
  JObj: TJSONObject;
begin
  if Args.Count < 2 then
    Exit(TCommandResult.Fail(
      'Usage: reg <list|get|set|del> <HKCU|HKLM\SubKey> [ValueName] [ValueData] [--type=sz|dword]'));

  Action := LowerCase(Args.Positional(0));
  KeyPath := Args.Positional(1);
  if not ParseRegistryRoot(KeyPath, RootKey, SubKey) then
    Exit(TCommandResult.Fail('Invalid registry hive (use HKCU, HKLM, HKCR, or HKU): ' + KeyPath));

  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := RootKey;

    if Action = 'list' then
    begin
      if not Reg.OpenKeyReadOnly(SubKey) then
        Exit(TCommandResult.Fail('Cannot open registry key: ' + KeyPath));
      var SubKeys := TStringList.Create;
      var ValNames := TStringList.Create;
      var SB := TStringBuilder.Create;
      try
        Reg.GetKeyNames(SubKeys);
        Reg.GetValueNames(ValNames);

        JObj := TJSONObject.Create;
        JObj.AddPair('key', KeyPath);
        var JKeys := TJSONArray.Create;
        for var K in SubKeys do
        begin
          JKeys.Add(K);
          SB.AppendLine('[KEY] ' + K);
        end;
        JObj.AddPair('subkeys', JKeys);

        var JVals := TJSONObject.Create;
        for var VN in ValNames do
        begin
          var SVal := '';
          case Reg.GetDataType(VN) of
            rdString, rdExpandString: SVal := Reg.ReadString(VN);
            rdInteger: SVal := IntToStr(Reg.ReadInteger(VN));
          else
            SVal := '<binary>';
          end;
          JVals.AddPair(IfThen(VN = '', '(Default)', VN), SVal);
          SB.AppendLine(Format('%-24s = %s', [IfThen(VN = '', '(Default)', VN), SVal]));
        end;
        JObj.AddPair('values', JVals);
        Exit(TCommandResult.Ok(SB.ToString, JObj));
      finally
        SB.Free;
        ValNames.Free;
        SubKeys.Free;
      end;
    end
    else if Action = 'get' then
    begin
      ValName := Args.Positional(2, '');
      if not Reg.OpenKeyReadOnly(SubKey) then
        Exit(TCommandResult.Fail('Cannot open registry key: ' + KeyPath));
      if not Reg.ValueExists(ValName) then
        Exit(TCommandResult.Fail('Registry value not found: ' + ValName));
      var SVal := '';
      case Reg.GetDataType(ValName) of
        rdString, rdExpandString: SVal := Reg.ReadString(ValName);
        rdInteger: SVal := IntToStr(Reg.ReadInteger(ValName));
      else
        SVal := '<binary>';
      end;
      JObj := TJSONObject.Create;
      JObj.AddPair('key', KeyPath);
      JObj.AddPair('name', ValName);
      JObj.AddPair('value', SVal);
      Exit(TCommandResult.Ok(SVal, JObj));
    end
    else if Action = 'set' then
    begin
      if Args.Count < 4 then
        Exit(TCommandResult.Fail('Usage: reg set <Key> <ValueName> <ValueData> [--type=sz|dword]'));
      ValName := Args.Positional(2);
      ValData := Args.Positional(3);
      ValType := LowerCase(Args.FlagValue('type', 't', 'sz'));

      Reg.Access := KEY_WRITE;
      if not Reg.OpenKey(SubKey, True) then
        Exit(TCommandResult.Fail('Cannot open/create registry key for writing: ' + KeyPath));
      if ValType = 'dword' then
        Reg.WriteInteger(ValName, StrToInt(ValData))
      else
        Reg.WriteString(ValName, ValData);
      Exit(TCommandResult.Ok(Format('Set %s\%s = %s', [KeyPath, ValName, ValData])));
    end
    else if Action = 'del' then
    begin
      ValName := Args.Positional(2, '');
      Reg.Access := KEY_WRITE;
      if ValName = '' then
      begin
        if not Reg.DeleteKey(SubKey) then
          Exit(TCommandResult.Fail('Failed to delete key: ' + KeyPath));
        Exit(TCommandResult.Ok('Deleted key: ' + KeyPath));
      end
      else
      begin
        if not Reg.OpenKey(SubKey, False) then
          Exit(TCommandResult.Fail('Cannot open key: ' + KeyPath));
        if not Reg.DeleteValue(ValName) then
          Exit(TCommandResult.Fail('Failed to delete value: ' + ValName));
        Exit(TCommandResult.Ok(Format('Deleted %s\%s', [KeyPath, ValName])));
      end;
    end;

    Result := TCommandResult.Fail('Unknown reg action: ' + Action);
  finally
    Reg.Free;
  end;
end;

{ --- Windows Services --- }

function ServiceStateToStr(State: DWORD): string;
begin
  case State of
    SERVICE_STOPPED:          Result := 'STOPPED';
    SERVICE_START_PENDING:    Result := 'START_PENDING';
    SERVICE_STOP_PENDING:     Result := 'STOP_PENDING';
    SERVICE_RUNNING:          Result := 'RUNNING';
    SERVICE_CONTINUE_PENDING: Result := 'CONTINUE_PENDING';
    SERVICE_PAUSE_PENDING:    Result := 'PAUSE_PENDING';
    SERVICE_PAUSED:           Result := 'PAUSED';
  else
    Result := 'UNKNOWN';
  end;
end;

type
  TServiceStatusProcessRec = record
    dwServiceType: DWORD;
    dwCurrentState: DWORD;
    dwControlsAccepted: DWORD;
    dwWin32ExitCode: DWORD;
    dwServiceSpecificExitCode: DWORD;
    dwCheckPoint: DWORD;
    dwWaitHint: DWORD;
    dwProcessId: DWORD;
    dwServiceFlags: DWORD;
  end;

  PEnumServiceStatusProcessRec = ^TEnumServiceStatusProcessRec;
  TEnumServiceStatusProcessRec = record
    lpServiceName: LPWSTR;
    lpDisplayName: LPWSTR;
    ServiceStatusProcess: TServiceStatusProcessRec;
  end;

function CmdSvc(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Action, SvcName, Filter, StateFilter: string;
  HSCM, HSvc: SC_HANDLE;
  BytesNeeded, ServicesReturned, ResumeHandle: DWORD;
  Buf: TBytes;
  Entry: PEnumServiceStatusProcessRec;
  Status: TServiceStatus;
  I: Integer;
  JArr: TJSONArray;
  JObj: TJSONObject;
  Rows: TList<TArray<string>>;
begin
  Action := LowerCase(Args.Positional(0, 'list'));

  if Action = 'list' then
  begin
    Filter := LowerCase(Args.FlagValue('filter', 'f', Args.Positional(1, '')));
    StateFilter := UpperCase(Args.FlagValue('state', 's', ''));

    HSCM := OpenSCManager(nil, nil, SC_MANAGER_ENUMERATE_SERVICE);
    if HSCM = 0 then
      Exit(TCommandResult.Fail('OpenSCManager failed: ' + SysErrorMessage(GetLastError)));
    try
      BytesNeeded := 0;
      ServicesReturned := 0;
      ResumeHandle := 0;
      EnumServicesStatusEx(HSCM, SC_ENUM_PROCESS_INFO, SERVICE_WIN32, SERVICE_STATE_ALL,
        nil, 0, @BytesNeeded, @ServicesReturned, @ResumeHandle, nil);

      if BytesNeeded = 0 then
        Exit(TCommandResult.Ok('No services returned.', TJSONArray.Create));

      ResumeHandle := 0;
      SetLength(Buf, BytesNeeded + 4096);
      if not EnumServicesStatusEx(HSCM, SC_ENUM_PROCESS_INFO, SERVICE_WIN32, SERVICE_STATE_ALL,
        @Buf[0], DWORD(Length(Buf)), @BytesNeeded, @ServicesReturned, @ResumeHandle, nil) then
        Exit(TCommandResult.Fail('EnumServicesStatusEx failed: ' + SysErrorMessage(GetLastError)));

      JArr := TJSONArray.Create;
      Rows := TList<TArray<string>>.Create;
      try
        for I := 0 to Integer(ServicesReturned) - 1 do
        begin
          Entry := PEnumServiceStatusProcessRec(PByte(@Buf[0]) + I * SizeOf(TEnumServiceStatusProcessRec));
          var Name := string(Entry.lpServiceName);
          var Disp := string(Entry.lpDisplayName);
          var St := ServiceStateToStr(Entry.ServiceStatusProcess.dwCurrentState);

          if (Filter <> '') and (Pos(Filter, LowerCase(Name)) = 0) and (Pos(Filter, LowerCase(Disp)) = 0) then
            Continue;
          if (StateFilter <> '') and (St <> StateFilter) then
            Continue;

          JObj := TJSONObject.Create;
          JObj.AddPair('name', Name);
          JObj.AddPair('displayName', Disp);
          JObj.AddPair('state', St);
          JObj.AddPair('pid', TJSONNumber.Create(Entry.ServiceStatusProcess.dwProcessId));
          JArr.AddElement(JObj);
          Rows.Add([St, IntToStr(Entry.ServiceStatusProcess.dwProcessId), Name, Disp]);
        end;
        Exit(TCommandResult.Ok(
          TConsoleHelper.RenderTable(['STATE', 'PID', 'SERVICE', 'DISPLAY NAME'],
            Rows.ToArray, Ctx.NoColor), JArr));
      finally
        Rows.Free;
      end;
    finally
      CloseServiceHandle(HSCM);
    end;
  end;

  SvcName := Args.Positional(1);
  if SvcName = '' then
    Exit(TCommandResult.Fail('Usage: svc <list|status|start|stop> <service-name>'));

  if Action = 'status' then
  begin
    HSCM := OpenSCManager(nil, nil, SC_MANAGER_CONNECT);
    if HSCM = 0 then Exit(TCommandResult.Fail('OpenSCManager failed'));
    try
      HSvc := OpenService(HSCM, PChar(SvcName), SERVICE_QUERY_STATUS);
      if HSvc = 0 then Exit(TCommandResult.Fail('Service not found or access denied: ' + SvcName));
      try
        if not QueryServiceStatus(HSvc, Status) then
          Exit(TCommandResult.Fail('QueryServiceStatus failed'));
        var St := ServiceStateToStr(Status.dwCurrentState);
        JObj := TJSONObject.Create;
        JObj.AddPair('name', SvcName);
        JObj.AddPair('state', St);
        Exit(TCommandResult.Ok(Format('%s: %s', [SvcName, St]), JObj));
      finally
        CloseServiceHandle(HSvc);
      end;
    finally
      CloseServiceHandle(HSCM);
    end;
  end
  else if Action = 'start' then
  begin
    HSCM := OpenSCManager(nil, nil, SC_MANAGER_CONNECT);
    if HSCM = 0 then Exit(TCommandResult.Fail('OpenSCManager failed (try running elevated)'));
    try
      HSvc := OpenService(HSCM, PChar(SvcName), SERVICE_START);
      if HSvc = 0 then Exit(TCommandResult.Fail('Cannot open service (admin required): ' + SvcName));
      try
        var DummyArgs: PChar := nil;
        if not StartService(HSvc, 0, DummyArgs) then
          Exit(TCommandResult.Fail('StartService failed: ' + SysErrorMessage(GetLastError)));
        Exit(TCommandResult.Ok('Start signal sent to service: ' + SvcName));
      finally
        CloseServiceHandle(HSvc);
      end;
    finally
      CloseServiceHandle(HSCM);
    end;
  end
  else if Action = 'stop' then
  begin
    HSCM := OpenSCManager(nil, nil, SC_MANAGER_CONNECT);
    if HSCM = 0 then Exit(TCommandResult.Fail('OpenSCManager failed (try running elevated)'));
    try
      HSvc := OpenService(HSCM, PChar(SvcName), SERVICE_STOP);
      if HSvc = 0 then Exit(TCommandResult.Fail('Cannot open service (admin required): ' + SvcName));
      try
        if not ControlService(HSvc, SERVICE_CONTROL_STOP, Status) then
          Exit(TCommandResult.Fail('StopService failed: ' + SysErrorMessage(GetLastError)));
        Exit(TCommandResult.Ok('Stop signal sent to service: ' + SvcName));
      finally
        CloseServiceHandle(HSvc);
      end;
    finally
      CloseServiceHandle(HSCM);
    end;
  end;

  Result := TCommandResult.Fail('Unknown svc action: ' + Action);
end;

{ --- HTTP Client & Network --- }

type
  TDownloadProgress = class
  public
    StartTick: UInt64;
    LastTick: UInt64;
    Quiet: Boolean;
    Aborted: Boolean;
    procedure OnReceiveData(const Sender: TObject; AContentLength, AReadCount: Int64; var AAbort: Boolean);
  end;

procedure TDownloadProgress.OnReceiveData(const Sender: TObject; AContentLength, AReadCount: Int64;
  var AAbort: Boolean);
var
  NowTick: UInt64;
  Pct, Filled: Integer;
  ElapsedSec, Speed: Double;
  Bar: string;
begin
  if TConsoleHelper.CtrlCPressed then
  begin
    AAbort := True;
    Aborted := True;
    Exit;
  end;
  if Quiet then Exit;
  NowTick := GetTickCount64;
  if (NowTick - LastTick < 120) and ((AContentLength <= 0) or (AReadCount < AContentLength)) then
    Exit;
  LastTick := NowTick;

  ElapsedSec := (NowTick - StartTick) / 1000.0;
  if ElapsedSec < 0.05 then ElapsedSec := 0.05;
  Speed := AReadCount / ElapsedSec;

  if AContentLength > 0 then
  begin
    Pct := Round((AReadCount / AContentLength) * 100.0);
    if Pct > 100 then Pct := 100;
    Filled := (Pct * 24) div 100;
    Bar := StringOfChar('#', Filled) + StringOfChar('-', 24 - Filled);
    TConsoleHelper.WriteOut(Format(#13'  [%s] %3d%%  %s / %s  (%s/s)   ',
      [Bar, Pct, FormatBytes(AReadCount), FormatBytes(AContentLength), FormatBytes(Round(Speed))]));
  end
  else
    TConsoleHelper.WriteOut(Format(#13'  Downloaded %s  (%s/s)   ',
      [FormatBytes(AReadCount), FormatBytes(Round(Speed))]));
end;

function CmdHttp(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Method, Url, BodyStr, OutFile, ContentType: string;
  Client: THTTPClient;
  Resp: IHTTPResponse;
  ReqBody: TStringStream;
  OutStream: TFileStream;
  Headers: TNetHeaders;
  JObj, JHeaders: TJSONObject;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail('Usage: http <get|post|put|delete|head> <url> [--body="..."] [--type=application/json] [--out=file]'));

  if Args.Count = 1 then
  begin
    Method := 'GET';
    Url := Args.Positional(0);
  end
  else
  begin
    Method := UpperCase(Args.Positional(0));
    Url := Args.Positional(1);
  end;

  BodyStr := Args.FlagValue('body', 'd', '');
  if (BodyStr = '') and Ctx.HasStdin then
    BodyStr := Ctx.StdinText;
  ContentType := Args.FlagValue('type', 't', 'application/json');
  OutFile := Args.FlagValue('out', 'o', '');

  Client := THTTPClient.Create;
  try
    Client.ConnectionTimeout := Args.FlagInt('timeout', '', 30000);
    Client.ResponseTimeout := Client.ConnectionTimeout;
    Client.UserAgent := APP_NAME + '/' + APP_VERSION;

    if Args.HasFlag('auth') then
      Headers := [TNetHeader.Create('Authorization', Args.FlagValue('auth'))];

    if OutFile <> '' then
    begin
      var FullOut := Ctx.ResolvePath(OutFile);
      OutStream := TFileStream.Create(FullOut, fmCreate);
      try
        try
          Resp := Client.Get(Url, OutStream, Headers);
        except
          OutStream.Free;
          OutStream := nil;
          if TFile.Exists(FullOut) then TFile.Delete(FullOut);
          raise;
        end;
      finally
        OutStream.Free;
      end;
      JObj := TJSONObject.Create;
      JObj.AddPair('status', TJSONNumber.Create(Resp.StatusCode));
      JObj.AddPair('savedTo', FullOut);
      JObj.AddPair('bytes', TJSONNumber.Create(TFile.GetSize(FullOut)));
      Exit(TCommandResult.Ok(Format('HTTP %d — Saved %s to %s',
        [Resp.StatusCode, FormatBytes(TFile.GetSize(FullOut)), FullOut]), JObj));
    end;

    ReqBody := nil;
    try
      if (Method = 'POST') or (Method = 'PUT') or (Method = 'PATCH') then
      begin
        ReqBody := TStringStream.Create(BodyStr, TEncoding.UTF8);
        Client.ContentType := ContentType;
      end;

      if Method = 'GET' then Resp := Client.Get(Url, nil, Headers)
      else if Method = 'POST' then Resp := Client.Post(Url, ReqBody, nil, Headers)
      else if Method = 'PUT' then Resp := Client.Put(Url, ReqBody, nil, Headers)
      else if Method = 'PATCH' then Resp := Client.Patch(Url, ReqBody, nil, Headers)
      else if Method = 'DELETE' then Resp := Client.Delete(Url, nil, Headers)
      else if Method = 'HEAD' then Resp := Client.Head(Url, Headers)
      else Exit(TCommandResult.Fail('Unsupported HTTP method: ' + Method));

      var RespText := Resp.ContentAsString();
      JObj := TJSONObject.Create;
      JObj.AddPair('status', TJSONNumber.Create(Resp.StatusCode));
      JObj.AddPair('statusText', Resp.StatusText);
      JHeaders := TJSONObject.Create;
      for var H in Resp.Headers do
        JHeaders.AddPair(H.Name, H.Value);
      JObj.AddPair('headers', JHeaders);
      JObj.AddPair('body', RespText);

      Result := TCommandResult.Ok(RespText, JObj);
    finally
      ReqBody.Free;
    end;
  finally
    Client.Free;
  end;
end;

function TcpConnectTest(const Host: string; Port: Integer; TimeoutMs: Integer;
  out LatencyMs: Int64): Boolean;
var
  WSAData: TWSAData;
  Hints: TAddrInfoW;
  Res: PAddrInfoW;
  Sock: TSocket;
  NonBlock: u_long;
  WriteSet: TFDSet;
  TV: TTimeVal;
  SockErr, ErrLen: Integer;
  StartTick: UInt64;
begin
  Result := False;
  LatencyMs := -1;
  if WSAStartup($0202, WSAData) <> 0 then Exit;
  try
    ZeroMemory(@Hints, SizeOf(Hints));
    Hints.ai_family := AF_UNSPEC;
    Hints.ai_socktype := SOCK_STREAM;
    Hints.ai_protocol := IPPROTO_TCP;
    Res := nil;
    if GetAddrInfoW(PWideChar(Host), PWideChar(IntToStr(Port)), Hints, Res) <> 0 then
      Exit;
    try
      var Cur := Res;
      while Cur <> nil do
      begin
        Sock := socket(Cur.ai_family, Cur.ai_socktype, Cur.ai_protocol);
        if Sock <> INVALID_SOCKET then
        try
          NonBlock := 1;
          ioctlsocket(Sock, LongInt(FIONBIO), NonBlock);
          StartTick := GetTickCount64;
          if connect(Sock, Cur.ai_addr^, Integer(Cur.ai_addrlen)) = 0 then
          begin
            LatencyMs := Int64(GetTickCount64 - StartTick);
            Exit(True);
          end;
          if WSAGetLastError = WSAEWOULDBLOCK then
          begin
            var ExceptSet: TFDSet;
            WriteSet.fd_count := 1;
            WriteSet.fd_array[0] := Sock;
            ExceptSet.fd_count := 1;
            ExceptSet.fd_array[0] := Sock;
            TV.tv_sec := TimeoutMs div 1000;
            TV.tv_usec := (TimeoutMs mod 1000) * 1000;
            if select(0, nil, @WriteSet, @ExceptSet, @TV) > 0 then
            begin
              if FD_ISSET(Sock, WriteSet) then
              begin
                SockErr := 0;
                ErrLen := SizeOf(SockErr);
                if (getsockopt(Sock, SOL_SOCKET, SO_ERROR, @SockErr, ErrLen) = 0) and (SockErr = 0) then
                begin
                  LatencyMs := Int64(GetTickCount64 - StartTick);
                  Exit(True);
                end;
              end;
            end;
          end;
        finally
          closesocket(Sock);
        end;
        Cur := Cur.ai_next;
      end;
    finally
      FreeAddrInfoW(Res^);
    end;
  finally
    WSACleanup;
  end;
end;

function GuessMimeType(const FileName: string): string;
var
  Ext: string;
begin
  Ext := LowerCase(ExtractFileExt(FileName));
  if (Ext = '.html') or (Ext = '.htm') then Result := 'text/html; charset=utf-8'
  else if Ext = '.css' then Result := 'text/css; charset=utf-8'
  else if Ext = '.js' then Result := 'application/javascript; charset=utf-8'
  else if Ext = '.json' then Result := 'application/json; charset=utf-8'
  else if Ext = '.png' then Result := 'image/png'
  else if (Ext = '.jpg') or (Ext = '.jpeg') then Result := 'image/jpeg'
  else if Ext = '.svg' then Result := 'image/svg+xml'
  else if (Ext = '.txt') or (Ext = '.pas') or (Ext = '.md') then Result := 'text/plain; charset=utf-8'
  else Result := 'application/octet-stream';
end;

function CmdNet(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Sub: string;
  ExtRes: TExternalProcResult;
  Lines: TArray<string>;
  Line: string;
  Parts: TArray<string>;
  JArr: TJSONArray;
  Rows: TList<TArray<string>>;
begin
  Sub := LowerCase(Args.Positional(0, 'ports'));
  if Sub = 'ports' then
  begin
    ExtRes := TShellEngine.RunExternal(Ctx, 'netstat', ['-ano'], '', 15000, True);
    if ExtRes.ExitCode <> 0 then
      Exit(TCommandResult.Fail('netstat failed: ' + ExtRes.ErrorMessage));

    var OnlyListen := Args.HasFlag('listen', 'l');
    Lines := ExtRes.StdOut.Replace(#13#10, #10).Split([#10]);
    JArr := TJSONArray.Create;
    Rows := TList<TArray<string>>.Create;
    try
      for Line in Lines do
      begin
        var Trimmed := Trim(Line);
        if not (Trimmed.StartsWith('TCP ') or Trimmed.StartsWith('UDP ')) then
          Continue;
        Parts := Trimmed.Split([' '], TStringSplitOptions.ExcludeEmpty);
        if Length(Parts) < 4 then Continue;

        var Proto := Parts[0];
        var LocalAddr := Parts[1];
        var ForeignAddr := Parts[2];
        var State := '';
        var Pid := '';
        if (Proto = 'TCP') and (Length(Parts) >= 5) then
        begin
          State := Parts[3];
          Pid := Parts[4];
        end
        else
        begin
          State := '-';
          Pid := Parts[3];
        end;

        if OnlyListen and (State <> 'LISTENING') then Continue;

        var JItem := TJSONObject.Create;
        JItem.AddPair('proto', Proto);
        JItem.AddPair('local', LocalAddr);
        JItem.AddPair('foreign', ForeignAddr);
        JItem.AddPair('state', State);
        JItem.AddPair('pid', TJSONNumber.Create(StrToIntDef(Pid, 0)));
        JArr.AddElement(JItem);
        Rows.Add([Proto, LocalAddr, ForeignAddr, State, Pid]);
      end;
      Exit(TCommandResult.Ok(
        TConsoleHelper.RenderTable(['PROTO', 'LOCAL', 'FOREIGN', 'STATE', 'PID'],
          Rows.ToArray, Ctx.NoColor), JArr));
    finally
      Rows.Free;
    end;
  end
  else if (Sub = 'dns') or (Sub = 'ip') then
  begin
    var Host := Args.Positional(1, '');
    var WSAData: TWSAData;
    if WSAStartup($0202, WSAData) <> 0 then
      Exit(TCommandResult.Fail('WSAStartup failed'));
    try
      if (Sub = 'ip') or (Host = '') then
      begin
        var HostBuf: array[0..255] of AnsiChar;
        if gethostname(@HostBuf[0], SizeOf(HostBuf)) = 0 then
          Host := string(AnsiString(HostBuf))
        else
          Host := 'localhost';
      end;

      var Hints: TAddrInfoW;
      var Res, Cur: PAddrInfoW;
      ZeroMemory(@Hints, SizeOf(Hints));
      Hints.ai_family := AF_UNSPEC;
      Hints.ai_socktype := SOCK_STREAM;
      Res := nil;
      if GetAddrInfoW(PWideChar(Host), nil, Hints, Res) <> 0 then
        Exit(TCommandResult.Fail('DNS resolution failed for: ' + Host));

      JArr := TJSONArray.Create;
      var SB := TStringBuilder.Create;
      try
        SB.AppendLine('Host: ' + Host);
        Cur := Res;
        while Cur <> nil do
        begin
          var AddrBuf: array[0..127] of WideChar;
          var AddrLen: DWORD := Length(AddrBuf);
          if WSAAddressToStringW(Cur.ai_addr^, Cur.ai_addrlen, nil, @AddrBuf[0], AddrLen) = 0 then
          begin
            var AddrStr := string(AddrBuf);
            var Fam := IfThen(Cur.ai_family = AF_INET6, 'IPv6', 'IPv4');
            var JItem := TJSONObject.Create;
            JItem.AddPair('family', Fam);
            JItem.AddPair('address', AddrStr);
            JArr.AddElement(JItem);
            SB.AppendLine(Format('  %-5s %s', [Fam, AddrStr]));
          end;
          Cur := Cur.ai_next;
        end;
        var JObj := TJSONObject.Create;
        JObj.AddPair('host', Host);
        JObj.AddPair('addresses', JArr);
        Exit(TCommandResult.Ok(SB.ToString, JObj));
      finally
        SB.Free;
        FreeAddrInfoW(Res^);
      end;
    finally
      WSACleanup;
    end;
  end
  else if Sub = 'tcping' then
  begin
    var Host := Args.Positional(1, '');
    var Port := StrToIntDef(Args.Positional(2, ''), 0);
    var Timeout := Args.FlagInt('timeout', 't', 3000);
    if (Host = '') or (Port <= 0) then
      Exit(TCommandResult.Fail('Usage: net tcping <host> <port> [--timeout=3000]'));

    var Latency: Int64 := -1;
    var Open := TcpConnectTest(Host, Port, Timeout, Latency);
    var JObj := TJSONObject.Create;
    JObj.AddPair('host', Host);
    JObj.AddPair('port', TJSONNumber.Create(Port));
    JObj.AddPair('open', TJSONBool.Create(Open));
    JObj.AddPair('latencyMs', TJSONNumber.Create(Latency));
    if Open then
      Exit(TCommandResult.Ok(Format('%s:%d OPEN (%d ms)', [Host, Port, Latency]), JObj))
    else
      Exit(TCommandResult.Fail(Format('%s:%d CLOSED/TIMEOUT', [Host, Port]), 1, JObj));
  end
  else if Sub = 'scan' then
  begin
    var Host := Args.Positional(1, '127.0.0.1');
    var PortsStr := Args.FlagValue('ports', 'p', '21,22,80,443,1433,3000,3306,5432,6379,8080');
    var Timeout := Args.FlagInt('timeout', 't', 500);
    JArr := TJSONArray.Create;
    Rows := TList<TArray<string>>.Create;
    try
      for var PS in PortsStr.Split([',']) do
      begin
        var Port := StrToIntDef(Trim(PS), 0);
        if Port <= 0 then Continue;
        var Latency: Int64 := -1;
        var Open := TcpConnectTest(Host, Port, Timeout, Latency);
        var JItem := TJSONObject.Create;
        JItem.AddPair('port', TJSONNumber.Create(Port));
        JItem.AddPair('open', TJSONBool.Create(Open));
        JItem.AddPair('latencyMs', TJSONNumber.Create(Latency));
        JArr.AddElement(JItem);
        Rows.Add([IntToStr(Port), IfThen(Open, 'OPEN', 'CLOSED'),
          IfThen(Open, IntToStr(Latency) + ' ms', '-')]);
      end;
      Exit(TCommandResult.Ok(
        TConsoleHelper.RenderTable(['PORT', 'STATE', 'LATENCY'], Rows.ToArray, Ctx.NoColor), JArr));
    finally
      Rows.Free;
    end;
  end
  else if Sub = 'ping' then
  begin
    var Host := Args.Positional(1, '');
    if Host = '' then Exit(TCommandResult.Fail('Usage: net ping <host> [--count=4]'));
    var Cnt := Args.FlagValue('count', 'n', '4');
    ExtRes := TShellEngine.RunExternal(Ctx, 'ping', ['-n', Cnt, Host], '', 30000, True);
    var JObj := TJSONObject.Create;
    JObj.AddPair('host', Host);
    JObj.AddPair('exitCode', TJSONNumber.Create(ExtRes.ExitCode));
    JObj.AddPair('output', ExtRes.StdOut);
    if ExtRes.ExitCode <> 0 then
      Exit(TCommandResult.Fail(ExtRes.StdOut, ExtRes.ExitCode, JObj))
    else
      Exit(TCommandResult.Ok(ExtRes.StdOut, JObj));
  end
  else if Sub = 'download' then
  begin
    var Url := Args.Positional(1, '');
    var OutPath := Args.FlagValue('out', 'o', '');
    if Url = '' then Exit(TCommandResult.Fail('Usage: net download <url> [--out=file]'));
    if OutPath = '' then
    begin
      var CleanUrl := Url;
      var QIdx := Pos('?', CleanUrl);
      if QIdx > 0 then CleanUrl := Copy(CleanUrl, 1, QIdx - 1);
      var HIdx := Pos('#', CleanUrl);
      if HIdx > 0 then CleanUrl := Copy(CleanUrl, 1, HIdx - 1);
      var Slash := LastDelimiter('/', CleanUrl);
      OutPath := IfThen(Slash > 0, Copy(CleanUrl, Slash + 1, MaxInt), 'download.bin');
      if OutPath = '' then OutPath := 'download.bin';
    end;
    var FullOut := Ctx.ResolvePath(OutPath);
    var Client := THTTPClient.Create;
    try
      Client.UserAgent := APP_NAME + '/' + APP_VERSION;
      Client.ResponseTimeout := 300000;
      Client.AutomaticDecompression := [];
      var Prog := TDownloadProgress.Create;
      Prog.StartTick := GetTickCount64;
      Prog.LastTick := 0;
      Prog.Quiet := Ctx.Quiet or (Ctx.Format = ofJson) or (Ctx.Format = ofNdJson);
      Client.OnReceiveData := Prog.OnReceiveData;
      var FS := TFileStream.Create(FullOut, fmCreate);
      var Resp: IHTTPResponse;
      try
        try
          Resp := Client.Get(Url, FS);
          if not Prog.Quiet then TConsoleHelper.WriteOutLn;
          if Prog.Aborted then
            raise Exception.Create('Download cancelled by user (Ctrl+C)');
        except
          FS.Free;
          FS := nil;
          if TFile.Exists(FullOut) then TFile.Delete(FullOut);
          raise;
        end;
      finally
        Client.OnReceiveData := nil;
        Prog.Free;
        FS.Free;
      end;
      var Sz := TFile.GetSize(FullOut);
      var Sha := THashSHA2.GetHashStringFromFile(FullOut, THashSHA2.TSHA2Version.SHA256);
      var JObj := TJSONObject.Create;
      JObj.AddPair('url', Url);
      JObj.AddPair('status', TJSONNumber.Create(Resp.StatusCode));
      JObj.AddPair('path', FullOut);
      JObj.AddPair('bytes', TJSONNumber.Create(Sz));
      JObj.AddPair('sha256', Sha);
      Exit(TCommandResult.Ok(Format('Downloaded %s (%s) -> %s' + sLineBreak + 'SHA256: %s',
        [Url, FormatBytes(Sz), FullOut, Sha]), JObj));
    finally
      Client.Free;
    end;
  end
  else if Sub = 'serve' then
  begin
    var ServeRoot := Ctx.ResolvePath(Args.Positional(1, '.'));
    var Port := Args.FlagInt('port', 'p', 8080);
    if not TDirectory.Exists(ServeRoot) then
      Exit(TCommandResult.Fail('Directory not found: ' + ServeRoot));

    var WSAData: TWSAData;
    if WSAStartup($0202, WSAData) <> 0 then
      Exit(TCommandResult.Fail('WSAStartup failed'));
    try
      var SrvSock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
      if SrvSock = INVALID_SOCKET then
        Exit(TCommandResult.Fail('socket() failed'));
      try
        var ReuseVal: Integer := 1;
        setsockopt(SrvSock, SOL_SOCKET, SO_REUSEADDR, @ReuseVal, SizeOf(ReuseVal));

        var Addr: TSockAddrIn;
        ZeroMemory(@Addr, SizeOf(Addr));
        Addr.sin_family := AF_INET;
        Addr.sin_addr.S_addr := htonl(INADDR_ANY);
        Addr.sin_port := htons(Word(Port));

        if bind(SrvSock, TSockAddr(Addr), SizeOf(Addr)) <> 0 then
          Exit(TCommandResult.Fail(Format('Failed to bind port %d', [Port])));
        if listen(SrvSock, 16) <> 0 then
          Exit(TCommandResult.Fail('listen() failed'));

        var ServeRootPrefix := IncludeTrailingPathDelimiter(TPath.GetFullPath(ServeRoot));
        TConsoleHelper.WriteOutLn(Format('Serving %s on http://127.0.0.1:%d (Ctrl+C to stop)',
          [ServeRoot, Port]));

        while True do
        begin
          var CliSock := accept(SrvSock, nil, nil);
          if CliSock = INVALID_SOCKET then Break;
          try
            var ReqBuf: array[0..4095] of AnsiChar;
            var RecvLen := recv(CliSock, ReqBuf, SizeOf(ReqBuf) - 1, 0);
            if RecvLen > 0 then
            begin
              ReqBuf[RecvLen] := #0;
              var ReqLine := string(AnsiString(ReqBuf)).Split([#13#10, #10])[0];
              var ReqParts := ReqLine.Split([' ']);
              var UrlPath: string := '/';
              if Length(ReqParts) >= 2 then UrlPath := ReqParts[1];
              var QPos := Pos('?', UrlPath);
              if QPos > 0 then UrlPath := Copy(UrlPath, 1, QPos - 1);
              UrlPath := TNetEncoding.URL.Decode(UrlPath);
              if UrlPath = '/' then UrlPath := '/index.html';

              var LocalFile := TPath.GetFullPath(TPath.Combine(ServeRoot,
                StringReplace(UrlPath.TrimLeft(['/']), '/', '\', [rfReplaceAll])));
              if LocalFile.StartsWith(ServeRootPrefix, True) and TFile.Exists(LocalFile) then
              begin
                try
                  var BodyBytes := TFile.ReadAllBytes(LocalFile);
                  var Hdr := Format('HTTP/1.1 200 OK'#13#10'Content-Type: %s'#13#10'Content-Length: %d'#13#10'Connection: close'#13#10#13#10,
                    [GuessMimeType(LocalFile), Length(BodyBytes)]);
                  var HdrBytes := TEncoding.ASCII.GetBytes(Hdr);
                  var Sent := 0;
                  while Sent < Length(HdrBytes) do
                  begin
                    var N := send(CliSock, HdrBytes[Sent], Length(HdrBytes) - Sent, 0);
                    if N <= 0 then Break;
                    Inc(Sent, N);
                  end;
                  Sent := 0;
                  while Sent < Length(BodyBytes) do
                  begin
                    var N := send(CliSock, BodyBytes[Sent], Length(BodyBytes) - Sent, 0);
                    if N <= 0 then Break;
                    Inc(Sent, N);
                  end;
                  TConsoleHelper.WriteOutLn('200 ' + UrlPath);
                except
                  var Err500 := TEncoding.UTF8.GetBytes('HTTP/1.1 500 Internal Server Error'#13#10'Content-Length: 5'#13#10'Connection: close'#13#10#13#10'Error');
                  send(CliSock, Err500[0], Length(Err500), 0);
                  TConsoleHelper.WriteOutLn('500 ' + UrlPath);
                end;
              end
              else
              begin
                var Msg := TEncoding.UTF8.GetBytes('HTTP/1.1 404 Not Found'#13#10'Content-Length: 9'#13#10'Connection: close'#13#10#13#10'Not Found');
                send(CliSock, Msg[0], Length(Msg), 0);
                TConsoleHelper.WriteOutLn('404 ' + UrlPath);
              end;
            end;
          finally
            closesocket(CliSock);
          end;
        end;
        Exit(TCommandResult.Ok('Server stopped.'));
      finally
        closesocket(SrvSock);
      end;
    finally
      WSACleanup;
    end;
  end;

  Result := TCommandResult.Fail('Usage: net <ports|dns|ip|tcping|scan|ping|download|serve> [args...]');
end;

function CmdTerminal(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Action, FragDir, FragPath, ExePath: string;
  AllUsers: Boolean;
  JObj: TJSONObject;
begin
  Action := LowerCase(Args.Positional(0, 'status'));
  AllUsers := Args.HasFlag('all-users');
  if AllUsers then
    FragDir := TPath.Combine(Ctx.GetEnvVar('ProgramData'), 'Microsoft\Windows Terminal\Fragments\AgentWinCLI')
  else
    FragDir := TPath.Combine(Ctx.GetEnvVar('LOCALAPPDATA'), 'Microsoft\Windows Terminal\Fragments\AgentWinCLI');
  FragPath := TPath.Combine(FragDir, 'agentwincli.json');
  ExePath := ParamStr(0);

  if Action = 'install' then
  begin
    TDirectory.CreateDirectory(FragDir);
    var EscExe := StringReplace(ExePath, '\', '\\', [rfReplaceAll]);
    var IconCandidate := TPath.GetFullPath(TPath.Combine(ExtractFileDir(ExePath), '..\assets\app_icon.png'));
    var IconLine := '';
    if TFile.Exists(IconCandidate) then
      IconLine := '      "icon": "' + StringReplace(IconCandidate, '\', '\\', [rfReplaceAll]) + '",' + sLineBreak;
    var FragJson :=
      '{' + sLineBreak +
      '  "profiles": [' + sLineBreak +
      '    {' + sLineBreak +
      '      "name": "AgentWinCLI (awcli)",' + sLineBreak +
      '      "commandline": "\"' + EscExe + '\"", ' + sLineBreak +
      IconLine +
      '      "startingDirectory": "%USERPROFILE%",' + sLineBreak +
      '      "colorScheme": "AgentWinCLI Dark",' + sLineBreak +
      '      "tabTitle": "AgentWinCLI"' + sLineBreak +
      '    }' + sLineBreak +
      '  ],' + sLineBreak +
      '  "schemes": [' + sLineBreak +
      '    {' + sLineBreak +
      '      "name": "AgentWinCLI Dark",' + sLineBreak +
      '      "background": "#12161F",' + sLineBreak +
      '      "foreground": "#E2E8F0",' + sLineBreak +
      '      "cursorColor": "#61DAFB",' + sLineBreak +
      '      "selectionBackground": "#2B3B55",' + sLineBreak +
      '      "black": "#1E2430", "red": "#F87171", "green": "#4ADE80", "yellow": "#FACC15",' + sLineBreak +
      '      "blue": "#60A5FA", "purple": "#C084FC", "cyan": "#22D3EE", "white": "#E2E8F0",' + sLineBreak +
      '      "brightBlack": "#64748B", "brightRed": "#FCA5A5", "brightGreen": "#86EFAC", "brightYellow": "#FDE047",' + sLineBreak +
      '      "brightBlue": "#93C5FD", "brightPurple": "#D8B4FE", "brightCyan": "#67E8F9", "brightWhite": "#F8FAFC"' + sLineBreak +
      '    }' + sLineBreak +
      '  ]' + sLineBreak +
      '}' + sLineBreak;
    TFile.WriteAllText(FragPath, FragJson, TEncoding.UTF8);
    JObj := TJSONObject.Create;
    JObj.AddPair('installed', TJSONBool.Create(True));
    JObj.AddPair('fragmentPath', FragPath);
    JObj.AddPair('executable', ExePath);
    Exit(TCommandResult.Ok('Installed Windows Terminal profile fragment: ' + FragPath, JObj));
  end
  else if Action = 'uninstall' then
  begin
    if TFile.Exists(FragPath) then TFile.Delete(FragPath);
    Exit(TCommandResult.Ok('Removed Windows Terminal profile fragment: ' + FragPath));
  end
  else if Action = 'status' then
  begin
    var Inst := TFile.Exists(FragPath);
    JObj := TJSONObject.Create;
    JObj.AddPair('installed', TJSONBool.Create(Inst));
    JObj.AddPair('fragmentPath', FragPath);
    Exit(TCommandResult.Ok(Format('Windows Terminal Profile: %s (%s)',
      [IfThen(Inst, 'INSTALLED', 'NOT INSTALLED'), FragPath]), JObj));
  end;

  Result := TCommandResult.Fail('Usage: terminal <install|uninstall|status> [--all-users]');
end;

{ --- GitHub Self-Update (update check|install|notes) --- }

function NormalizeSemVer(const S: string): string;
var
  DashPos: Integer;
begin
  Result := Trim(S);
  if Result.StartsWith('v', True) then
    Delete(Result, 1, 1);
  DashPos := Pos('-', Result);
  if DashPos > 0 then
    Result := Copy(Result, 1, DashPos - 1);
end;

function CompareSemVer(const A, B: string): Integer;
var
  PA, PB: TArray<string>;
  I, VA, VB, MaxLen: Integer;
begin
  PA := NormalizeSemVer(A).Split(['.']);
  PB := NormalizeSemVer(B).Split(['.']);
  MaxLen := Length(PA);
  if Length(PB) > MaxLen then MaxLen := Length(PB);
  for I := 0 to MaxLen - 1 do
  begin
    if I < Length(PA) then VA := StrToIntDef(PA[I], 0) else VA := 0;
    if I < Length(PB) then VB := StrToIntDef(PB[I], 0) else VB := 0;
    if VA < VB then Exit(-1);
    if VA > VB then Exit(1);
  end;
  Result := 0;
end;

function CmdUpdate(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Sub, Repo, ApiUrl, BodyText: string;
  Client: THTTPClient;
  Resp: IHTTPResponse;
  Headers: TNetHeaders;
  JVal: TJSONValue;
  JRel, JOut: TJSONObject;
  TagName, LatestVer, RelName, RelUrl, PublishedAt, RelNotes: string;
  InstallerUrl, InstallerName, PortableUrl, PortableName: string;
  AssetsArr: TJSONArray;
  UpdateAvail: Boolean;
begin
  Sub := LowerCase(Args.Positional(0, 'check'));
  if not MatchText(Sub, ['check', 'install', 'notes', 'status']) then
    Exit(TCommandResult.Fail('Usage: update <check|install|notes> [--repo=owner/repo] [--force] [--portable] [--silent]'));

  Repo := Args.FlagValue('repo', 'r', '');
  if Repo = '' then Repo := Trim(Ctx.GetVar('AWCLI_UPDATE_REPO'));
  if Repo = '' then Repo := Trim(GetEnvironmentVariable('AWCLI_UPDATE_REPO'));
  if Repo = '' then Repo := APP_GITHUB_REPO;

  ApiUrl := Format('https://api.github.com/repos/%s/releases/latest', [Repo]);

  Client := THTTPClient.Create;
  try
    Client.UserAgent := APP_NAME + '/' + APP_VERSION;
    Client.ConnectionTimeout := 15000;
    Client.ResponseTimeout := 30000;
    Client.HandleRedirects := True;
    Headers := [TNetHeader.Create('Accept', 'application/vnd.github+json')];

    try
      Resp := Client.Get(ApiUrl, nil, Headers);
    except
      on E: Exception do
        Exit(TCommandResult.Fail('Failed to reach GitHub API: ' + E.Message));
    end;

    if Resp.StatusCode <> 200 then
      Exit(TCommandResult.Fail(Format('GitHub API returned HTTP %d for %s', [Resp.StatusCode, Repo])));

    BodyText := Resp.ContentAsString(TEncoding.UTF8);
    JVal := TJSONObject.ParseJSONValue(BodyText);
    if (JVal = nil) or not (JVal is TJSONObject) then
    begin
      JVal.Free;
      Exit(TCommandResult.Fail('Invalid JSON response from GitHub API'));
    end;

    try
      JRel := TJSONObject(JVal);
      TagName := ''; JRel.TryGetValue<string>('tag_name', TagName);
      RelName := ''; JRel.TryGetValue<string>('name', RelName);
      RelUrl := ''; JRel.TryGetValue<string>('html_url', RelUrl);
      PublishedAt := ''; JRel.TryGetValue<string>('published_at', PublishedAt);
      RelNotes := ''; JRel.TryGetValue<string>('body', RelNotes);
      LatestVer := NormalizeSemVer(TagName);

      InstallerUrl := ''; InstallerName := '';
      PortableUrl := ''; PortableName := '';
      if JRel.TryGetValue<TJSONArray>('assets', AssetsArr) then
      begin
        for var AVal in AssetsArr do
        begin
          if not (AVal is TJSONObject) then Continue;
          var AObj := TJSONObject(AVal);
          var AName := ''; var AUrl := '';
          AObj.TryGetValue<string>('name', AName);
          AObj.TryGetValue<string>('browser_download_url', AUrl);
          if AName.EndsWith('.exe', True) then
          begin
            if Pos('setup', LowerCase(AName)) > 0 then
            begin
              InstallerName := AName;
              InstallerUrl := AUrl;
            end
            else if SameText(AName, 'AgentWinCLI.exe') or SameText(AName, 'awcli.exe') then
            begin
              PortableName := AName;
              PortableUrl := AUrl;
            end;
          end;
        end;
      end;

      UpdateAvail := CompareSemVer(APP_VERSION, LatestVer) < 0;

      if Sub = 'notes' then
      begin
        JOut := TJSONObject.Create;
        JOut.AddPair('version', LatestVer);
        JOut.AddPair('releaseUrl', RelUrl);
        JOut.AddPair('notes', RelNotes);
        Exit(TCommandResult.Ok(Format('# %s (%s)' + sLineBreak + '%s', [RelName, TagName, RelNotes]), JOut));
      end;

      if (Sub = 'check') or (Sub = 'status') then
      begin
        JOut := TJSONObject.Create;
        JOut.AddPair('repo', Repo);
        JOut.AddPair('currentVersion', APP_VERSION);
        JOut.AddPair('latestVersion', LatestVer);
        JOut.AddPair('tag', TagName);
        JOut.AddPair('updateAvailable', TJSONBool.Create(UpdateAvail));
        JOut.AddPair('publishedAt', PublishedAt);
        JOut.AddPair('releaseUrl', RelUrl);
        JOut.AddPair('installerAsset', InstallerName);
        JOut.AddPair('installerUrl', InstallerUrl);
        JOut.AddPair('portableAsset', PortableName);
        JOut.AddPair('portableUrl', PortableUrl);

        var StatusLine: string;
        if UpdateAvail then
          StatusLine := Format('Update available: v%s -> v%s (%s)' + sLineBreak +
            'Release: %s' + sLineBreak +
            'Run `awcli update install` to upgrade.',
            [APP_VERSION, LatestVer, PublishedAt, RelUrl])
        else
          StatusLine := Format('%s is up to date (v%s). Latest release: %s (%s)',
            [APP_NAME, APP_VERSION, TagName, RelUrl]);
        Exit(TCommandResult.Ok(StatusLine, JOut));
      end;

      // Sub = 'install'
      var Force := Args.HasFlag('force', 'f');
      var UsePortable := Args.HasFlag('portable', 'p') or (InstallerUrl = '');
      var Silent := Args.HasFlag('silent', 's');

      if (not UpdateAvail) and (not Force) then
      begin
        JOut := TJSONObject.Create;
        JOut.AddPair('updated', TJSONBool.Create(False));
        JOut.AddPair('currentVersion', APP_VERSION);
        JOut.AddPair('latestVersion', LatestVer);
        Exit(TCommandResult.Ok(Format('Already up to date (v%s). Pass --force to reinstall.', [APP_VERSION]), JOut));
      end;

      if (not UsePortable) and (InstallerUrl <> '') then
      begin
        var TempPath := TPath.Combine(TPath.GetTempPath, InstallerName);
        TConsoleHelper.WriteOutLn(Format('Downloading %s (v%s)...', [InstallerName, LatestVer]));
        Client.ResponseTimeout := 300000;
        Client.AutomaticDecompression := [];
        var Prog := TDownloadProgress.Create;
        Prog.StartTick := GetTickCount64;
        Prog.LastTick := 0;
        Prog.Quiet := Ctx.Quiet or (Ctx.Format = ofJson) or (Ctx.Format = ofNdJson);
        Client.OnReceiveData := Prog.OnReceiveData;
        var FS := TFileStream.Create(TempPath, fmCreate);
        try
          try
            var DlResp := Client.Get(InstallerUrl, FS);
            if not Prog.Quiet then TConsoleHelper.WriteOutLn;
            if Prog.Aborted then
              raise Exception.Create('Download cancelled by user (Ctrl+C)');
            if DlResp.StatusCode <> 200 then
              raise Exception.CreateFmt('Download failed with HTTP %d', [DlResp.StatusCode]);
          except
            FS.Free;
            FS := nil;
            if TFile.Exists(TempPath) then TFile.Delete(TempPath);
            raise;
          end;
        finally
          Client.OnReceiveData := nil;
          Prog.Free;
          FS.Free;
        end;

        var Sha := THashSHA2.GetHashStringFromFile(TempPath, THashSHA2.TSHA2Version.SHA256);
        var InstParams := '';
        if Silent then
          InstParams := '/SILENT /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS';

        var ExecRes := ShellExecuteW(0, 'open', PChar(TempPath), PChar(InstParams), nil, SW_SHOWNORMAL);
        if ExecRes <= 32 then
          Exit(TCommandResult.Fail(Format('Downloaded installer to %s, but failed to launch (code %d).', [TempPath, ExecRes])));

        Ctx.ShouldExit := True; // Release exe lock for Inno Setup
        JOut := TJSONObject.Create;
        JOut.AddPair('updated', TJSONBool.Create(True));
        JOut.AddPair('mode', 'installer');
        JOut.AddPair('version', LatestVer);
        JOut.AddPair('installerPath', TempPath);
        JOut.AddPair('sha256', Sha);
        Exit(TCommandResult.Ok(Format('Launched installer %s (SHA256: %s).', [TempPath, Sha]), JOut));
      end
      else if PortableUrl <> '' then
      begin
        var CurExe := ParamStr(0);
        var NewExe := CurExe + '.new';
        var OldExe := CurExe + '.old';
        TConsoleHelper.WriteOutLn(Format('Downloading portable %s (v%s)...', [PortableName, LatestVer]));
        Client.ResponseTimeout := 300000;
        Client.AutomaticDecompression := [];
        var Prog := TDownloadProgress.Create;
        Prog.StartTick := GetTickCount64;
        Prog.LastTick := 0;
        Prog.Quiet := Ctx.Quiet or (Ctx.Format = ofJson) or (Ctx.Format = ofNdJson);
        Client.OnReceiveData := Prog.OnReceiveData;
        var FS := TFileStream.Create(NewExe, fmCreate);
        try
          try
            var DlResp := Client.Get(PortableUrl, FS);
            if not Prog.Quiet then TConsoleHelper.WriteOutLn;
            if Prog.Aborted then
              raise Exception.Create('Download cancelled by user (Ctrl+C)');
            if DlResp.StatusCode <> 200 then
              raise Exception.CreateFmt('Download failed with HTTP %d', [DlResp.StatusCode]);
          except
            FS.Free;
            FS := nil;
            if TFile.Exists(NewExe) then TFile.Delete(NewExe);
            raise;
          end;
        finally
          Client.OnReceiveData := nil;
          Prog.Free;
          FS.Free;
        end;

        if TFile.Exists(OldExe) then
          try TFile.Delete(OldExe); except end;
        if not RenameFile(CurExe, OldExe) then
          Exit(TCommandResult.Fail('Could not rename running executable (try running without --portable or as Admin).'));
        if not RenameFile(NewExe, CurExe) then
        begin
          RenameFile(OldExe, CurExe);
          Exit(TCommandResult.Fail('Could not swap new executable into place.'));
        end;
        MoveFileExW(PChar(OldExe), nil, MOVEFILE_DELAY_UNTIL_REBOOT);

        JOut := TJSONObject.Create;
        JOut.AddPair('updated', TJSONBool.Create(True));
        JOut.AddPair('mode', 'portable');
        JOut.AddPair('version', LatestVer);
        JOut.AddPair('path', CurExe);
        Exit(TCommandResult.Ok(Format('Updated %s to v%s! Restart awcli to use the new version.', [CurExe, LatestVer]), JOut));
      end
      else
        Exit(TCommandResult.Fail(Format('Release %s has no Windows .exe assets. Visit %s', [TagName, RelUrl])));
    finally
      JVal.Free;
    end;
  finally
    Client.Free;
  end;
end;

procedure RegisterWindowsCommands;
var
  Reg: TCommandRegistry;
  M: TCommandMeta;
begin
  Reg := TCommandRegistry.Instance;

  M := Default(TCommandMeta);
  M.Name := 'reg'; M.Category := 'windows';
  M.Summary := 'Read, list, set, or delete Windows Registry keys and values';
  M.Usage := 'reg <list|get|set|del> <HKCU|HKLM\SubKey> [Name] [Value] [--type=sz|dword]';
  M.IsDestructive := True;
  Reg.RegisterCommand(M, CmdReg);

  M := Default(TCommandMeta);
  M.Name := 'svc'; M.Category := 'windows';
  M.Summary := 'List, inspect, start, or stop Windows Services';
  M.Usage := 'svc <list|status|start|stop> [name] [--filter=text] [--state=running|stopped]';
  Reg.RegisterCommand(M, CmdSvc);

  M := Default(TCommandMeta);
  M.Name := 'http'; M.Category := 'network';
  M.Summary := 'HTTP client (GET, POST, PUT, DELETE, HEAD) and file downloader';
  M.Usage := 'http [method] <url> [--body="..."] [--type=application/json] [--out=file]';
  Reg.RegisterCommand(M, CmdHttp);

  M := Default(TCommandMeta);
  M.Name := 'net'; M.Category := 'network';
  M.Summary := 'Network toolkit: ports, DNS, IP, TCP ping, port scan, ICMP ping, download, HTTP serve';
  M.Usage := 'net <ports|dns|ip|tcping|scan|ping|download|serve> [args...]';
  Reg.RegisterCommand(M, CmdNet);

  M := Default(TCommandMeta);
  M.Name := 'terminal'; M.Category := 'windows';
  M.Summary := 'Install, remove, or check the AgentWinCLI profile in Windows Terminal';
  M.Usage := 'terminal <install|uninstall|status> [--all-users]';
  Reg.RegisterCommand(M, CmdTerminal);

  M := Default(TCommandMeta);
  M.Name := 'update'; M.Category := 'windows';
  M.Summary := 'Check for and install AgentWinCLI updates directly from GitHub Releases';
  M.Usage := 'update [check|install|notes] [--repo=AymenStudios/AgentWinCLI] [--force] [--portable] [--silent]';
  Reg.RegisterCommand(M, CmdUpdate);
end;

end.
