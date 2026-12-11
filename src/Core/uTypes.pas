unit uTypes;

interface

uses
  System.SysUtils, System.Classes, System.JSON, System.Generics.Collections;

const
  APP_NAME    = 'AgentWinCLI';
  APP_CMD     = 'awcli';
  APP_VERSION = '1.0.2';
  APP_AUTHOR  = 'Aymen Abdelouahab';
  APP_COMPANY = 'Atlasco Polytechnology';
  APP_GITHUB_REPO = 'AymenStudios/AgentWinCLI';

type
  TOutputFormat = (ofAuto, ofPlain, ofTable, ofJson, ofNdJson);

  TCommandParamSpec = record
    Name: string;
    ParamType: string; // 'string', 'integer', 'boolean', 'array'
    Description: string;
    Required: Boolean;
    DefaultValue: string;
    class function Create(const AName, AType, ADesc: string;
      ARequired: Boolean = False; const ADefault: string = ''): TCommandParamSpec; static;
  end;

  TCommandMeta = record
    Name: string;
    Aliases: TArray<string>;
    Category: string;
    Summary: string;
    Usage: string;
    Examples: TArray<string>;
    Params: TArray<TCommandParamSpec>;
    IsDestructive: Boolean;
  end;

  TCommandResult = record
    ExitCode: Integer;
    Success: Boolean;
    Message: string;
    TextOutput: string;
    ErrorMessage: string;
    JsonData: TJSONValue; // Owned by caller/renderer after return
    class function Ok(const AText: string = ''; AJson: TJSONValue = nil;
      const AMessage: string = ''): TCommandResult; static;
    class function Fail(const AError: string; AExitCode: Integer = 1;
      AJson: TJSONValue = nil): TCommandResult; static;
    procedure FreeData;
  end;

  TParsedArgs = class
  private
    FPositionals: TList<string>;
    FFlags: TDictionary<string, string>;
    FBoolFlags: TDictionary<string, Boolean>;
    FRawArgs: TArray<string>;
  public
    constructor Create(const AArgs: TArray<string>);
    destructor Destroy; override;

    function Count: Integer;
    function Positional(Index: Integer; const Default: string = ''): string;
    function PositionalsFrom(StartIndex: Integer): TArray<string>;
    function HasFlag(const Name: string; const ShortName: string = ''): Boolean;
    function FlagValue(const Name: string; const ShortName: string = '';
      const Default: string = ''): string;
    function FlagInt(const Name: string; const ShortName: string = '';
      Default: Integer = 0): Integer;
    function RawArgs: TArray<string>;
    function AllFlags: TDictionary<string, string>;
  end;

  TExecContext = class
  private
    FCwd: string;
    FFormat: TOutputFormat;
    FStdinText: string;
    FHasStdin: Boolean;
    FInteractive: Boolean;
    FAgentMode: Boolean;
    FQuiet: Boolean;
    FNoColor: Boolean;
    FEnvOverrides: TDictionary<string, string>;
    FVars: TDictionary<string, string>;
    FAliases: TDictionary<string, string>;
    FHistory: TStringList;
    FShouldExit: Boolean;
    FLastExitCode: Integer;
  public
    constructor Create;
    destructor Destroy; override;

    function ResolvePath(const APath: string): string;
    function GetEnvVar(const Name: string): string;
    procedure SetEnvVar(const Name, Value: string);
    procedure UnsetEnvVar(const Name: string);
    function GetVar(const Name: string): string;
    function TryGetVar(const Name: string; out Value: string): Boolean;
    procedure SetVar(const Name, Value: string);
    procedure UnsetVar(const Name: string);

    property Cwd: string read FCwd write FCwd;
    property Format: TOutputFormat read FFormat write FFormat;
    property StdinText: string read FStdinText write FStdinText;
    property HasStdin: Boolean read FHasStdin write FHasStdin;
    property Interactive: Boolean read FInteractive write FInteractive;
    property AgentMode: Boolean read FAgentMode write FAgentMode;
    property Quiet: Boolean read FQuiet write FQuiet;
    property NoColor: Boolean read FNoColor write FNoColor;
    property EnvOverrides: TDictionary<string, string> read FEnvOverrides;
    property Vars: TDictionary<string, string> read FVars;
    property Aliases: TDictionary<string, string> read FAliases;
    property History: TStringList read FHistory;
    property ShouldExit: Boolean read FShouldExit write FShouldExit;
    property LastExitCode: Integer read FLastExitCode write FLastExitCode;
  end;

  TCommandHandler = reference to function(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;

  TRegisteredCommand = class
  public
    Meta: TCommandMeta;
    Handler: TCommandHandler;
  end;

  TCommandRegistry = class
  private
    FCommands: TObjectDictionary<string, TRegisteredCommand>;
    FAliasMap: TDictionary<string, string>;
    class var FInstance: TCommandRegistry;
  public
    constructor Create;
    destructor Destroy; override;
    class function Instance: TCommandRegistry;
    class procedure ReleaseInstance;

    procedure RegisterCommand(const AMeta: TCommandMeta; const AHandler: TCommandHandler);
    function Find(const AName: string): TRegisteredCommand;
    function AllCommands: TArray<TRegisteredCommand>;
    function Categories: TArray<string>;
    function BuildSchemaJson(const FilterCmd: string = ''): TJSONObject;
  end;

function FormatBytes(Bytes: Int64): string;
function IsoTimestamp(const DT: TDateTime): string;
function ParseOutputFormat(const S: string): TOutputFormat;

implementation

uses
  System.IOUtils, System.DateUtils, System.StrUtils, System.Generics.Defaults,
  Winapi.Windows;

{ TCommandParamSpec }

class function TCommandParamSpec.Create(const AName, AType, ADesc: string;
  ARequired: Boolean; const ADefault: string): TCommandParamSpec;
begin
  Result.Name := AName;
  Result.ParamType := AType;
  Result.Description := ADesc;
  Result.Required := ARequired;
  Result.DefaultValue := ADefault;
end;

{ TCommandResult }

class function TCommandResult.Ok(const AText: string; AJson: TJSONValue;
  const AMessage: string): TCommandResult;
begin
  Result.ExitCode := 0;
  Result.Success := True;
  Result.Message := AMessage;
  Result.TextOutput := AText;
  Result.ErrorMessage := '';
  Result.JsonData := AJson;
end;

class function TCommandResult.Fail(const AError: string; AExitCode: Integer;
  AJson: TJSONValue): TCommandResult;
begin
  if AExitCode = 0 then
    AExitCode := 1;
  Result.ExitCode := AExitCode;
  Result.Success := False;
  Result.Message := '';
  Result.TextOutput := '';
  Result.ErrorMessage := AError;
  Result.JsonData := AJson;
end;

procedure TCommandResult.FreeData;
begin
  FreeAndNil(JsonData);
end;

{ TParsedArgs }

function IsBoolOnlyFlag(const Key: string): Boolean;
const
  BOOL_FLAGS: array[0..25] of string = (
    'a', 'all', 'r', 'recursive', 'l', 'listen', 'i', 'ignore-case',
    'u', 'unique', 'c', 'count', 'h', 'help', 'v', 'version',
    'dry-run', 'reverse', 'bare', 'upper', 'multi', 'append',
    'hash', 'numbers', 'force', 'quiet'
  );
var
  S: string;
begin
  for S in BOOL_FLAGS do
    if SameText(Key, S) then Exit(True);
  Result := False;
end;

constructor TParsedArgs.Create(const AArgs: TArray<string>);
var
  I, EqPos: Integer;
  Token, Key, Val: string;
  EndOfFlags: Boolean;
begin
  inherited Create;
  FRawArgs := AArgs;
  FPositionals := TList<string>.Create;
  FFlags := TDictionary<string, string>.Create(TIStringComparer.Ordinal);
  FBoolFlags := TDictionary<string, Boolean>.Create(TIStringComparer.Ordinal);
  EndOfFlags := False;

  I := 0;
  while I < Length(AArgs) do
  begin
    Token := AArgs[I];
    if not EndOfFlags and (Token = '--') then
    begin
      EndOfFlags := True;
      Inc(I);
      Continue;
    end;

    if not EndOfFlags and Token.StartsWith('--') and (Length(Token) > 2) then
    begin
      Key := Copy(Token, 3, MaxInt);
      EqPos := Pos('=', Key);
      if EqPos > 0 then
      begin
        Val := Copy(Key, EqPos + 1, MaxInt);
        Key := Copy(Key, 1, EqPos - 1);
        FFlags.AddOrSetValue(Key, Val);
        FBoolFlags.AddOrSetValue(Key, True);
      end
      else
      begin
        FBoolFlags.AddOrSetValue(Key, True);
        if (not IsBoolOnlyFlag(Key)) and (I + 1 < Length(AArgs)) and
           ((not AArgs[I + 1].StartsWith('-')) or ((Length(AArgs[I + 1]) > 1) and CharInSet(AArgs[I + 1][2], ['0'..'9']))) then
        begin
          FFlags.AddOrSetValue(Key, AArgs[I + 1]);
          Inc(I);
        end;
      end;
    end
    else if not EndOfFlags and Token.StartsWith('-') and (Length(Token) > 1) and
            not CharInSet(Token[2], ['0'..'9']) then
    begin
      Key := Copy(Token, 2, MaxInt);
      EqPos := Pos('=', Key);
      if EqPos > 0 then
      begin
        Val := Copy(Key, EqPos + 1, MaxInt);
        Key := Copy(Key, 1, EqPos - 1);
        FFlags.AddOrSetValue(Key, Val);
        FBoolFlags.AddOrSetValue(Key, True);
      end
      else if Length(Key) = 1 then
      begin
        FBoolFlags.AddOrSetValue(Key, True);
        if (not IsBoolOnlyFlag(Key)) and (I + 1 < Length(AArgs)) and
           ((not AArgs[I + 1].StartsWith('-')) or ((Length(AArgs[I + 1]) > 1) and CharInSet(AArgs[I + 1][2], ['0'..'9']))) then
        begin
          FFlags.AddOrSetValue(Key, AArgs[I + 1]);
          Inc(I);
        end;
      end
      else
      begin
        // Combined short flags like -la or -rf
        for var C in Key do
          FBoolFlags.AddOrSetValue(C, True);
      end;
    end
    else
      FPositionals.Add(Token);

    Inc(I);
  end;
end;

destructor TParsedArgs.Destroy;
begin
  FPositionals.Free;
  FFlags.Free;
  FBoolFlags.Free;
  inherited;
end;

function TParsedArgs.Count: Integer;
begin
  Result := FPositionals.Count;
end;

function TParsedArgs.Positional(Index: Integer; const Default: string): string;
begin
  if (Index >= 0) and (Index < FPositionals.Count) then
    Result := FPositionals[Index]
  else
    Result := Default;
end;

function TParsedArgs.PositionalsFrom(StartIndex: Integer): TArray<string>;
var
  I: Integer;
begin
  if StartIndex >= FPositionals.Count then
    Exit(nil);
  SetLength(Result, FPositionals.Count - StartIndex);
  for I := StartIndex to FPositionals.Count - 1 do
    Result[I - StartIndex] := FPositionals[I];
end;

function TParsedArgs.HasFlag(const Name, ShortName: string): Boolean;
begin
  Result := FBoolFlags.ContainsKey(Name) or
    ((ShortName <> '') and FBoolFlags.ContainsKey(ShortName));
end;

function TParsedArgs.FlagValue(const Name, ShortName, Default: string): string;
begin
  if FFlags.TryGetValue(Name, Result) then
    Exit;
  if (ShortName <> '') and FFlags.TryGetValue(ShortName, Result) then
    Exit;
  Result := Default;
end;

function TParsedArgs.FlagInt(const Name, ShortName: string; Default: Integer): Integer;
begin
  Result := StrToIntDef(FlagValue(Name, ShortName, ''), Default);
end;

function TParsedArgs.RawArgs: TArray<string>;
begin
  Result := FRawArgs;
end;

function TParsedArgs.AllFlags: TDictionary<string, string>;
begin
  Result := FFlags;
end;

{ TExecContext }

constructor TExecContext.Create;
begin
  inherited Create;
  FCwd := GetCurrentDir;
  FFormat := ofAuto;
  FEnvOverrides := TDictionary<string, string>.Create(TIStringComparer.Ordinal);
  FVars := TDictionary<string, string>.Create(TIStringComparer.Ordinal);
  FAliases := TDictionary<string, string>.Create(TIStringComparer.Ordinal);
  FHistory := TStringList.Create;
  FShouldExit := False;
  FLastExitCode := 0;

  // Sensible default aliases for humans and agents
  FAliases.Add('dir', 'ls');
  FAliases.Add('ll', 'ls -l');
  FAliases.Add('la', 'ls -a');
  FAliases.Add('cls', 'clear');
  FAliases.Add('type', 'cat');
  FAliases.Add('del', 'rm');
  FAliases.Add('copy', 'cp');
  FAliases.Add('move', 'mv');
  FAliases.Add('md', 'mkdir');
  FAliases.Add('rg', 'grep');
end;

destructor TExecContext.Destroy;
begin
  FEnvOverrides.Free;
  FVars.Free;
  FAliases.Free;
  FHistory.Free;
  inherited;
end;

function TExecContext.ResolvePath(const APath: string): string;
var
  P: string;
begin
  P := Trim(APath);
  if P = '' then
    Exit(FCwd);

  // Expand ~ to user profile
  if (P = '~') or P.StartsWith('~/') or P.StartsWith('~\') then
  begin
    var Home := GetEnvVar('USERPROFILE');
    if Home <> '' then
      P := Home + Copy(P, 2, MaxInt);
  end;

  P := StringReplace(P, '/', '\', [rfReplaceAll]);
  if TPath.IsPathRooted(P) then
    Result := TPath.GetFullPath(P)
  else
    Result := TPath.GetFullPath(TPath.Combine(FCwd, P));
end;

function TExecContext.GetEnvVar(const Name: string): string;
begin
  if FEnvOverrides.TryGetValue(Name, Result) then
    Exit;
  Result := GetEnvironmentVariable(Name);
end;

procedure TExecContext.SetEnvVar(const Name, Value: string);
begin
  FEnvOverrides.AddOrSetValue(Name, Value);
  Winapi.Windows.SetEnvironmentVariable(PChar(Name), PChar(Value));
end;

procedure TExecContext.UnsetEnvVar(const Name: string);
begin
  FEnvOverrides.Remove(Name);
  Winapi.Windows.SetEnvironmentVariable(PChar(Name), nil);
end;

function TExecContext.TryGetVar(const Name: string; out Value: string): Boolean;
begin
  if SameText(Name, 'CWD') then
  begin
    Value := FCwd;
    Exit(True);
  end;
  if Name = '?' then
  begin
    Value := IntToStr(FLastExitCode);
    Exit(True);
  end;
  Result := FVars.TryGetValue(Name, Value);
end;

function TExecContext.GetVar(const Name: string): string;
begin
  if not TryGetVar(Name, Result) then
    Result := GetEnvVar(Name);
end;

procedure TExecContext.SetVar(const Name, Value: string);
begin
  FVars.AddOrSetValue(Name, Value);
end;

procedure TExecContext.UnsetVar(const Name: string);
begin
  FVars.Remove(Name);
end;

{ TCommandRegistry }

constructor TCommandRegistry.Create;
begin
  inherited Create;
  FCommands := TObjectDictionary<string, TRegisteredCommand>.Create([doOwnsValues], TIStringComparer.Ordinal);
  FAliasMap := TDictionary<string, string>.Create(TIStringComparer.Ordinal);
end;

destructor TCommandRegistry.Destroy;
begin
  FAliasMap.Free;
  FCommands.Free;
  inherited;
end;

class function TCommandRegistry.Instance: TCommandRegistry;
begin
  if FInstance = nil then
    FInstance := TCommandRegistry.Create;
  Result := FInstance;
end;

class procedure TCommandRegistry.ReleaseInstance;
begin
  FreeAndNil(FInstance);
end;

procedure TCommandRegistry.RegisterCommand(const AMeta: TCommandMeta;
  const AHandler: TCommandHandler);
var
  Cmd: TRegisteredCommand;
  Alias: string;
begin
  Cmd := TRegisteredCommand.Create;
  Cmd.Meta := AMeta;
  Cmd.Handler := AHandler;
  FCommands.AddOrSetValue(LowerCase(AMeta.Name), Cmd);
  for Alias in AMeta.Aliases do
    FAliasMap.AddOrSetValue(LowerCase(Alias), LowerCase(AMeta.Name));
end;

function TCommandRegistry.Find(const AName: string): TRegisteredCommand;
var
  Key, Target: string;
begin
  Key := LowerCase(AName);
  if FCommands.TryGetValue(Key, Result) then
    Exit;
  if FAliasMap.TryGetValue(Key, Target) then
    if FCommands.TryGetValue(Target, Result) then
      Exit;
  Result := nil;
end;

function TCommandRegistry.AllCommands: TArray<TRegisteredCommand>;
begin
  Result := FCommands.Values.ToArray;
  TArray.Sort<TRegisteredCommand>(Result,
    TComparer<TRegisteredCommand>.Construct(
      function(const L, R: TRegisteredCommand): Integer
      begin
        Result := CompareText(L.Meta.Category, R.Meta.Category);
        if Result = 0 then
          Result := CompareText(L.Meta.Name, R.Meta.Name);
      end));
end;

function TCommandRegistry.Categories: TArray<string>;
var
  SetDict: TDictionary<string, Boolean>;
  Cmd: TRegisteredCommand;
begin
  SetDict := TDictionary<string, Boolean>.Create(TIStringComparer.Ordinal);
  try
    for Cmd in FCommands.Values do
      SetDict.AddOrSetValue(Cmd.Meta.Category, True);
    Result := SetDict.Keys.ToArray;
    TArray.Sort<string>(Result);
  finally
    SetDict.Free;
  end;
end;

function TCommandRegistry.BuildSchemaJson(const FilterCmd: string): TJSONObject;
var
  Arr, ExArr, AliasArr, ReqArr: TJSONArray;
  CmdObj, InputSchema, PropsObj, PropObj: TJSONObject;
  Cmd: TRegisteredCommand;
  P: TCommandParamSpec;
  S: string;
begin
  Result := TJSONObject.Create;
  Result.AddPair('name', APP_NAME);
  Result.AddPair('version', APP_VERSION);
  Arr := TJSONArray.Create;
  Result.AddPair('commands', Arr);

  for Cmd in AllCommands do
  begin
    if (FilterCmd <> '') and not SameText(Cmd.Meta.Name, FilterCmd) then
      Continue;

    CmdObj := TJSONObject.Create;
    CmdObj.AddPair('name', Cmd.Meta.Name);
    CmdObj.AddPair('category', Cmd.Meta.Category);
    CmdObj.AddPair('summary', Cmd.Meta.Summary);
    CmdObj.AddPair('usage', Cmd.Meta.Usage);
    CmdObj.AddPair('destructive', TJSONBool.Create(Cmd.Meta.IsDestructive));

    AliasArr := TJSONArray.Create;
    for S in Cmd.Meta.Aliases do
      AliasArr.Add(S);
    CmdObj.AddPair('aliases', AliasArr);

    ExArr := TJSONArray.Create;
    for S in Cmd.Meta.Examples do
      ExArr.Add(S);
    CmdObj.AddPair('examples', ExArr);

    InputSchema := TJSONObject.Create;
    InputSchema.AddPair('type', 'object');
    PropsObj := TJSONObject.Create;
    ReqArr := TJSONArray.Create;
    for P in Cmd.Meta.Params do
    begin
      PropObj := TJSONObject.Create;
      PropObj.AddPair('type', P.ParamType);
      PropObj.AddPair('description', P.Description);
      if P.DefaultValue <> '' then
        PropObj.AddPair('default', P.DefaultValue);
      PropsObj.AddPair(P.Name, PropObj);
      if P.Required then
        ReqArr.Add(P.Name);
    end;
    InputSchema.AddPair('properties', PropsObj);
    if ReqArr.Count > 0 then
      InputSchema.AddPair('required', ReqArr)
    else
      ReqArr.Free;
    CmdObj.AddPair('inputSchema', InputSchema);

    Arr.AddElement(CmdObj);
  end;
end;

{ Helpers }

function FormatBytes(Bytes: Int64): string;
const
  KB = 1024;
  MB = KB * 1024;
  GB = Int64(MB) * 1024;
begin
  if Bytes >= GB then
    Result := Format('%.2f GB', [Bytes / GB])
  else if Bytes >= MB then
    Result := Format('%.2f MB', [Bytes / MB])
  else if Bytes >= KB then
    Result := Format('%.1f KB', [Bytes / KB])
  else
    Result := Format('%d B', [Bytes]);
end;

function IsoTimestamp(const DT: TDateTime): string;
begin
  Result := DateToISO8601(DT, False);
end;

function ParseOutputFormat(const S: string): TOutputFormat;
var
  L: string;
begin
  L := LowerCase(Trim(S));
  if L = 'json' then Exit(ofJson);
  if L = 'ndjson' then Exit(ofNdJson);
  if L = 'table' then Exit(ofTable);
  if L = 'plain' then Exit(ofPlain);
  Result := ofAuto;
end;

initialization

finalization
  TCommandRegistry.ReleaseInstance;

end.
