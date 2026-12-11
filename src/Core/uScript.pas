unit uScript;

interface

uses
  System.SysUtils, System.Classes, uTypes;

type
  TScriptEngine = class
  public
    class function IsBlockOpener(const Line: string): Boolean;
    class function IsBlockCloser(const Line: string): Boolean;
    class function ExpandCmdSubst(Ctx: TExecContext; const Text: string): string;
    class function EvalExpr(Ctx: TExecContext; const Expr: string): string;
    class function EvalBool(Ctx: TExecContext; const Expr: string): Boolean;
    class function RunSource(Ctx: TExecContext; const Source: string;
      const ScriptArgs: TArray<string> = nil; RenderOutput: Boolean = True): TCommandResult;
    class function RunFile(Ctx: TExecContext; const FilePath: string;
      const ScriptArgs: TArray<string> = nil; RenderOutput: Boolean = True): TCommandResult;
    class procedure ClearFunctions;
  end;

implementation

uses
  System.StrUtils, System.Math, System.JSON, System.IOUtils, System.Character,
  System.RegularExpressions, System.Generics.Collections, System.Generics.Defaults,
  uConsole, uShell;

type
  TScriptFunc = record
    Name: string;
    Params: TArray<string>;
    Body: TArray<string>;
  end;

  TFlowSignal = (fsNone, fsBreak, fsContinue, fsReturn);

var
  GFunctions: TDictionary<string, TScriptFunc> = nil;

procedure EnsureFuncs;
begin
  if GFunctions = nil then
    GFunctions := TDictionary<string, TScriptFunc>.Create(TIStringComparer.Ordinal);
end;

function IsNumericStr(const S: string; out D: Double): Boolean;
var
  FS: TFormatSettings;
begin
  FS := TFormatSettings.Invariant;
  Result := TryStrToFloat(Trim(S), D, FS);
end;

function NumToStr(D: Double): string;
var
  FS: TFormatSettings;
begin
  if (Abs(D - Round(D)) < 1e-9) and (Abs(D) < 1e15) then
    Result := IntToStr(Round(D))
  else
  begin
    FS := TFormatSettings.Invariant;
    Result := FloatToStr(D, FS);
  end;
end;

function StrToTruthy(const S: string): Boolean;
var
  L: string;
  D: Double;
begin
  L := LowerCase(Trim(S));
  if (L = '') or (L = 'false') or (L = '0') or (L = 'null') then
    Exit(False);
  if IsNumericStr(L, D) then
    Exit(Abs(D) > 1e-12);
  Result := True;
end;

{ --- Recursive-Descent Expression Evaluator --- }

type
  TExprParser = class
  private
    FCtx: TExecContext;
    FText: string;
    FPos: Integer;
    FLen: Integer;
    procedure SkipWS;
    function Peek(Offset: Integer = 0): Char;
    function MatchStr(const S: string): Boolean;
    function ParseOr: string;
    function ParseAnd: string;
    function ParseCompare: string;
    function ParseAddSub: string;
    function ParseMulDiv: string;
    function ParseUnary: string;
    function ParsePrimary: string;
    function CallBuiltin(const Name: string; const Args: TArray<string>): string;
    function InterpolateDoubleQuoted(const S: string): string;
  public
    constructor Create(ACtx: TExecContext; const AText: string);
    function Eval: string;
  end;

constructor TExprParser.Create(ACtx: TExecContext; const AText: string);
begin
  inherited Create;
  FCtx := ACtx;
  FText := AText;
  FPos := 1;
  FLen := Length(AText);
end;

procedure TExprParser.SkipWS;
begin
  while (FPos <= FLen) and FText[FPos].IsWhiteSpace do
    Inc(FPos);
end;

function TExprParser.Peek(Offset: Integer): Char;
var
  Idx: Integer;
begin
  Idx := FPos + Offset;
  if (Idx >= 1) and (Idx <= FLen) then
    Result := FText[Idx]
  else
    Result := #0;
end;

function TExprParser.MatchStr(const S: string): Boolean;
begin
  SkipWS;
  if Copy(FText, FPos, Length(S)) = S then
  begin
    Inc(FPos, Length(S));
    Exit(True);
  end;
  Result := False;
end;

function TExprParser.InterpolateDoubleQuoted(const S: string): string;
var
  SB: TStringBuilder;
  I, L, StartIdx: Integer;
  VarName: string;
begin
  if Pos('$', S) = 0 then Exit(S);
  SB := TStringBuilder.Create;
  try
    I := 1;
    L := Length(S);
    while I <= L do
    begin
      if (S[I] = '$') and (I < L) then
      begin
        if S[I + 1] = '{' then
        begin
          StartIdx := I + 2;
          Inc(I, 2);
          while (I <= L) and (S[I] <> '}') do Inc(I);
          VarName := Copy(S, StartIdx, I - StartIdx);
          if (I <= L) and (S[I] = '}') then Inc(I);
          SB.Append(FCtx.GetVar(VarName));
          Continue;
        end
        else if CharInSet(S[I + 1], ['?', '#', '0'..'9']) then
        begin
          SB.Append(FCtx.GetVar(S[I + 1]));
          Inc(I, 2);
          Continue;
        end
        else if CharInSet(S[I + 1], ['A'..'Z', 'a'..'z', '_']) then
        begin
          StartIdx := I + 1;
          Inc(I);
          while (I <= L) and CharInSet(S[I], ['A'..'Z', 'a'..'z', '0'..'9', '_']) do Inc(I);
          VarName := Copy(S, StartIdx, I - StartIdx);
          SB.Append(FCtx.GetVar(VarName));
          Continue;
        end;
      end;
      SB.Append(S[I]);
      Inc(I);
    end;
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

function TExprParser.CallBuiltin(const Name: string; const Args: TArray<string>): string;
var
  Fn, A0, A1, A2: string;
begin
  Fn := LowerCase(Name);
  if Length(Args) > 0 then A0 := Args[0] else A0 := '';
  if Length(Args) > 1 then A1 := Args[1] else A1 := '';
  if Length(Args) > 2 then A2 := Args[2] else A2 := '';

  if Fn = 'len' then Exit(IntToStr(Length(A0)));
  if Fn = 'upper' then Exit(UpperCase(A0));
  if Fn = 'lower' then Exit(LowerCase(A0));
  if Fn = 'trim' then Exit(Trim(A0));
  if Fn = 'replace' then Exit(StringReplace(A0, A1, A2, [rfReplaceAll]));
  if Fn = 'contains' then Exit(IfThen(Pos(A1, A0) > 0, 'true', 'false'));
  if Fn = 'startswith' then Exit(IfThen(A0.StartsWith(A1), 'true', 'false'));
  if Fn = 'endswith' then Exit(IfThen(A0.EndsWith(A1), 'true', 'false'));
  if Fn = 'substr' then Exit(Copy(A0, StrToIntDef(A1, 1), StrToIntDef(A2, MaxInt)));
  if Fn = 'env' then Exit(FCtx.GetEnvVar(A0));
  if Fn = 'exists' then
  begin
    var P := FCtx.ResolvePath(A0);
    Exit(IfThen(TFile.Exists(P) or TDirectory.Exists(P), 'true', 'false'));
  end;
  if Fn = 'isfile' then Exit(IfThen(TFile.Exists(FCtx.ResolvePath(A0)), 'true', 'false'));
  if Fn = 'isdir' then Exit(IfThen(TDirectory.Exists(FCtx.ResolvePath(A0)), 'true', 'false'));
  if Fn = 'read' then
  begin
    var P := FCtx.ResolvePath(A0);
    if TFile.Exists(P) then Exit(TFile.ReadAllText(P, TEncoding.UTF8))
    else Exit('');
  end;
  if Fn = 'json_get' then
  begin
    var JVal := TJSONObject.ParseJSONValue(A0);
    if JVal = nil then Exit('');
    try
      var Found: TJSONValue;
      if JVal.TryGetValue<TJSONValue>(A1, Found) then
      begin
        if Found is TJSONString then Exit(TJSONString(Found).Value)
        else Exit(Found.ToJSON);
      end;
      Exit('');
    finally
      JVal.Free;
    end;
  end;
  if Fn = 'int' then
  begin
    var D: Double;
    if IsNumericStr(A0, D) then Exit(IntToStr(Trunc(D)))
    else Exit('0');
  end;
  if Fn = 'str' then Exit(A0);
  if Fn = 'now' then Exit(IsoTimestamp(Now));
  if Fn = 'date' then Exit(FormatDateTime('yyyy-mm-dd', Now));
  if Fn = 'uuid' then Exit(LowerCase(TGUID.NewGuid.ToString.Trim(['{', '}'])));
  if Fn = 'path_join' then Exit(TPath.Combine(A0, A1));
  if Fn = 'basename' then Exit(ExtractFileName(A0));
  if Fn = 'dirname' then Exit(ExtractFileDir(A0));
  if Fn = 'ext' then Exit(ExtractFileExt(A0));
  if Fn = 'count_lines' then
  begin
    if A0 = '' then Exit('0');
    Exit(IntToStr(Length(A0.Replace(#13#10, #10).Split([#10]))));
  end;
  if Fn = 'min' then
  begin
    var D0, D1: Double;
    if IsNumericStr(A0, D0) and IsNumericStr(A1, D1) then Exit(NumToStr(Min(D0, D1)))
    else Exit(A0);
  end;
  if Fn = 'max' then
  begin
    var D0, D1: Double;
    if IsNumericStr(A0, D0) and IsNumericStr(A1, D1) then Exit(NumToStr(Max(D0, D1)))
    else Exit(A0);
  end;
  if Fn = 'abs' then
  begin
    var D0: Double;
    if IsNumericStr(A0, D0) then Exit(NumToStr(Abs(D0)))
    else Exit('0');
  end;
  if Fn = 'regex_match' then
    Exit(IfThen(TRegEx.IsMatch(A0, A1), 'true', 'false'));
  if Fn = 'regex_replace' then
    Exit(TRegEx.Replace(A0, A1, A2));

  // User-defined script function?
  EnsureFuncs;
  var UF: TScriptFunc;
  if GFunctions.TryGetValue(Name, UF) then
  begin
    for var K := 0 to High(UF.Params) do
      if K <= High(Args) then FCtx.SetVar(UF.Params[K], Args[K])
      else FCtx.SetVar(UF.Params[K], '');
    var Res := TScriptEngine.RunSource(FCtx, string.Join(sLineBreak, UF.Body), Args, False);
    try
      Exit(TrimRight(Res.TextOutput));
    finally
      Res.FreeData;
    end;
  end;

  raise Exception.Create('Unknown script function: ' + Name);
end;

function TExprParser.ParsePrimary: string;
var
  C: Char;
  StartIdx: Integer;
  SB: TStringBuilder;
begin
  SkipWS;
  C := Peek;

  // Parenthesized expression
  if C = '(' then
  begin
    Inc(FPos);
    Result := ParseOr;
    SkipWS;
    if Peek = ')' then Inc(FPos);
    Exit;
  end;

  // Single-quoted literal string
  if C = '''' then
  begin
    Inc(FPos);
    StartIdx := FPos;
    while (FPos <= FLen) and (FText[FPos] <> '''') do Inc(FPos);
    Result := Copy(FText, StartIdx, FPos - StartIdx);
    if Peek = '''' then Inc(FPos);
    Exit;
  end;

  // Double-quoted interpolated string
  if C = '"' then
  begin
    Inc(FPos);
    SB := TStringBuilder.Create;
    try
      while (FPos <= FLen) and (FText[FPos] <> '"') do
      begin
        if (FText[FPos] = '\') and (FPos < FLen) then
        begin
          Inc(FPos);
          case FText[FPos] of
            'n': SB.Append(#10);
            'r': SB.Append(#13);
            't': SB.Append(#9);
          else
            SB.Append(FText[FPos]);
          end;
        end
        else
          SB.Append(FText[FPos]);
        Inc(FPos);
      end;
      if Peek = '"' then Inc(FPos);
      Result := InterpolateDoubleQuoted(SB.ToString);
    finally
      SB.Free;
    end;
    Exit;
  end;

  // Command substitution $(...)
  if (C = '$') and (Peek(1) = '(') then
  begin
    Inc(FPos, 2);
    StartIdx := FPos;
    var Depth := 1;
    while (FPos <= FLen) and (Depth > 0) do
    begin
      if FText[FPos] = '(' then Inc(Depth)
      else if FText[FPos] = ')' then Dec(Depth);
      if Depth > 0 then Inc(FPos);
    end;
    var CmdStr := Copy(FText, StartIdx, FPos - StartIdx);
    if Peek = ')' then Inc(FPos);
    var Res := TShellEngine.ExecuteLine(FCtx, CmdStr, False);
    try
      Result := TrimRight(Res.TextOutput);
    finally
      Res.FreeData;
    end;
    Exit;
  end;

  // Variable $name or ${name}
  if C = '$' then
  begin
    Inc(FPos);
    if Peek = '{' then
    begin
      Inc(FPos);
      StartIdx := FPos;
      while (FPos <= FLen) and (FText[FPos] <> '}') do Inc(FPos);
      var VName := Copy(FText, StartIdx, FPos - StartIdx);
      if Peek = '}' then Inc(FPos);
      Exit(FCtx.GetVar(VName));
    end
    else if CharInSet(Peek, ['?', '#', '0'..'9']) then
    begin
      var VName := string(Peek);
      Inc(FPos);
      Exit(FCtx.GetVar(VName));
    end
    else
    begin
      StartIdx := FPos;
      while (FPos <= FLen) and CharInSet(FText[FPos], ['A'..'Z', 'a'..'z', '0'..'9', '_']) do
        Inc(FPos);
      Exit(FCtx.GetVar(Copy(FText, StartIdx, FPos - StartIdx)));
    end;
  end;

  // Number literal
  if CharInSet(C, ['0'..'9']) then
  begin
    StartIdx := FPos;
    while (FPos <= FLen) and CharInSet(FText[FPos], ['0'..'9', '.']) do
      Inc(FPos);
    Exit(Copy(FText, StartIdx, FPos - StartIdx));
  end;

  // Identifier, boolean literal, or function call name(...)
  if CharInSet(C, ['A'..'Z', 'a'..'z', '_']) then
  begin
    StartIdx := FPos;
    while (FPos <= FLen) and CharInSet(FText[FPos], ['A'..'Z', 'a'..'z', '0'..'9', '_']) do
      Inc(FPos);
    var Ident := Copy(FText, StartIdx, FPos - StartIdx);
    SkipWS;
    if Peek = '(' then
    begin
      Inc(FPos); // consume '('
      var CallArgs := TList<string>.Create;
      try
        SkipWS;
        if Peek <> ')' then
        repeat
          CallArgs.Add(ParseOr);
          SkipWS;
        until not MatchStr(',');
        if Peek = ')' then Inc(FPos);
        Exit(CallBuiltin(Ident, CallArgs.ToArray));
      finally
        CallArgs.Free;
      end;
    end;

    if SameText(Ident, 'true') then Exit('true');
    if SameText(Ident, 'false') then Exit('false');
    var Val: string;
    if FCtx.TryGetVar(Ident, Val) then Exit(Val);
    Exit(Ident);
  end;

  Result := '';
end;

function TExprParser.ParseUnary: string;
var
  D: Double;
begin
  SkipWS;
  if MatchStr('!') then
    Exit(IfThen(not StrToTruthy(ParseUnary), 'true', 'false'));
  if (Peek = '-') and CharInSet(Peek(1), ['0'..'9', '$', '(', 'A'..'Z', 'a'..'z', '_', '-', ' ']) then
  begin
    Inc(FPos);
    var V := ParseUnary;
    if IsNumericStr(V, D) then Exit(NumToStr(-D))
    else Exit('-' + V);
  end;
  Result := ParsePrimary;
end;

function TExprParser.ParseMulDiv: string;
var
  L, R: string;
  DL, DR: Double;
begin
  L := ParseUnary;
  while True do
  begin
    SkipWS;
    if MatchStr('*') then
    begin
      R := ParseUnary;
      if IsNumericStr(L, DL) and IsNumericStr(R, DR) then L := NumToStr(DL * DR)
      else L := '0';
    end
    else if MatchStr('/') then
    begin
      R := ParseUnary;
      if IsNumericStr(L, DL) and IsNumericStr(R, DR) and (Abs(DR) > 1e-12) then
        L := NumToStr(DL / DR)
      else
        L := '0';
    end
    else if MatchStr('%') then
    begin
      R := ParseUnary;
      if IsNumericStr(L, DL) and IsNumericStr(R, DR) and (Trunc(DR) <> 0) then
        L := IntToStr(Trunc(DL) mod Trunc(DR))
      else
        L := '0';
    end
    else
      Break;
  end;
  Result := L;
end;

function TExprParser.ParseAddSub: string;
var
  L, R: string;
  DL, DR: Double;
begin
  L := ParseMulDiv;
  while True do
  begin
    SkipWS;
    if MatchStr('+') then
    begin
      R := ParseMulDiv;
      if IsNumericStr(L, DL) and IsNumericStr(R, DR) then
        L := NumToStr(DL + DR)
      else
        L := L + R;
    end
    else if MatchStr('-') then
    begin
      R := ParseMulDiv;
      if IsNumericStr(L, DL) and IsNumericStr(R, DR) then
        L := NumToStr(DL - DR)
      else
        L := '0';
    end
    else
      Break;
  end;
  Result := L;
end;

function TExprParser.ParseCompare: string;
var
  L, R, Op: string;
  DL, DR: Double;
  Cmp: Integer;
begin
  L := ParseAddSub;
  SkipWS;
  Op := '';
  if MatchStr('==') then Op := '=='
  else if MatchStr('!=') then Op := '!='
  else if MatchStr('<=') then Op := '<='
  else if MatchStr('>=') then Op := '>='
  else if MatchStr('~=') then Op := '~='
  else if MatchStr('<') then Op := '<'
  else if MatchStr('>') then Op := '>';

  if Op = '' then Exit(L);
  R := ParseAddSub;

  if Op = '~=' then
    Exit(IfThen(TRegEx.IsMatch(L, R), 'true', 'false'));

  if IsNumericStr(L, DL) and IsNumericStr(R, DR) then
  begin
    if Abs(DL - DR) < 1e-9 then Cmp := 0
    else if DL < DR then Cmp := -1
    else Cmp := 1;
  end
  else
    Cmp := CompareStr(L, R);

  if Op = '==' then Result := IfThen(Cmp = 0, 'true', 'false')
  else if Op = '!=' then Result := IfThen(Cmp <> 0, 'true', 'false')
  else if Op = '<'  then Result := IfThen(Cmp < 0, 'true', 'false')
  else if Op = '<=' then Result := IfThen(Cmp <= 0, 'true', 'false')
  else if Op = '>'  then Result := IfThen(Cmp > 0, 'true', 'false')
  else if Op = '>=' then Result := IfThen(Cmp >= 0, 'true', 'false')
  else Result := 'false';
end;

function TExprParser.ParseAnd: string;
var
  L, R: string;
begin
  L := ParseCompare;
  while MatchStr('&&') do
  begin
    R := ParseCompare;
    L := IfThen(StrToTruthy(L) and StrToTruthy(R), 'true', 'false');
  end;
  Result := L;
end;

function TExprParser.ParseOr: string;
var
  L, R: string;
begin
  L := ParseAnd;
  while MatchStr('||') do
  begin
    R := ParseAnd;
    L := IfThen(StrToTruthy(L) or StrToTruthy(R), 'true', 'false');
  end;
  Result := L;
end;

function TExprParser.Eval: string;
begin
  Result := ParseOr;
end;

{ --- TScriptEngine --- }

class function TScriptEngine.IsBlockOpener(const Line: string): Boolean;
var
  L: string;
begin
  L := LowerCase(Trim(Line));
  Result := L.StartsWith('if ') or L.StartsWith('for ') or L.StartsWith('while ') or
            L.StartsWith('fn ') or L.StartsWith('match ') or
            (L = 'try') or L.StartsWith('try ');
end;

class function TScriptEngine.IsBlockCloser(const Line: string): Boolean;
begin
  Result := SameText(Trim(Line), 'end');
end;

class function TScriptEngine.ExpandCmdSubst(Ctx: TExecContext; const Text: string): string;
var
  SB: TStringBuilder;
  I, Len, StartIdx, Depth: Integer;
begin
  if Pos('$(', Text) = 0 then Exit(Text);
  SB := TStringBuilder.Create;
  try
    I := 1;
    Len := Length(Text);
    while I <= Len do
    begin
      if (Text[I] = '$') and (I < Len) and (Text[I + 1] = '(') then
      begin
        Inc(I, 2);
        StartIdx := I;
        Depth := 1;
        while (I <= Len) and (Depth > 0) do
        begin
          if Text[I] = '(' then Inc(Depth)
          else if Text[I] = ')' then Dec(Depth);
          if Depth > 0 then Inc(I);
        end;
        var InnerCmd := Copy(Text, StartIdx, I - StartIdx);
        if (I <= Len) and (Text[I] = ')') then Inc(I);
        var Res := TShellEngine.ExecuteLine(Ctx, InnerCmd, False);
        try
          SB.Append(TrimRight(Res.TextOutput));
        finally
          Res.FreeData;
        end;
        Continue;
      end;
      SB.Append(Text[I]);
      Inc(I);
    end;
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

class function TScriptEngine.EvalExpr(Ctx: TExecContext; const Expr: string): string;
var
  P: TExprParser;
begin
  P := TExprParser.Create(Ctx, Expr);
  try
    Result := P.Eval;
  finally
    P.Free;
  end;
end;

class function TScriptEngine.EvalBool(Ctx: TExecContext; const Expr: string): Boolean;
begin
  Result := StrToTruthy(EvalExpr(Ctx, Expr));
end;

class procedure TScriptEngine.ClearFunctions;
begin
  if GFunctions <> nil then
    GFunctions.Clear;
end;

function FindMatchingEnd(const Lines: TArray<string>; StartIdx: Integer): Integer;
var
  I, Depth: Integer;
  T: string;
begin
  Depth := 0;
  for I := StartIdx to High(Lines) do
  begin
    T := Trim(Lines[I]);
    if (T = '') or T.StartsWith('#') then Continue;
    if TScriptEngine.IsBlockOpener(T) then
      Inc(Depth)
    else if TScriptEngine.IsBlockCloser(T) then
    begin
      Dec(Depth);
      if Depth = 0 then Exit(I);
    end;
  end;
  Result := High(Lines);
end;

function ExecBlock(Ctx: TExecContext; const Lines: TArray<string>;
  StartIdx, EndIdx: Integer; RenderOutput: Boolean;
  out Signal: TFlowSignal; out RetVal: string;
  StopOnError: Boolean = False; RecDepth: Integer = 0): TCommandResult;
const
  MAX_LOOP_ITERS = 100000;
  MAX_REC_DEPTH = 64;
var
  I: Integer;
  Line, LowerLine: string;
begin
  Result := TCommandResult.Ok('');
  Signal := fsNone;
  RetVal := '';
  if RecDepth > MAX_REC_DEPTH then
    Exit(TCommandResult.Fail('Maximum script recursion depth exceeded (64)'));

  try
  I := StartIdx;
  while (I <= EndIdx) and not Ctx.ShouldExit do
  begin
    Line := Trim(Lines[I]);
    if (Line = '') or Line.StartsWith('#') then
    begin
      Inc(I);
      Continue;
    end;

    LowerLine := LowerCase(Line);

    // break / continue / return
    if LowerLine = 'break' then
    begin
      Signal := fsBreak;
      Exit;
    end;
    if LowerLine = 'continue' then
    begin
      Signal := fsContinue;
      Exit;
    end;
    if (LowerLine = 'return') or LowerLine.StartsWith('return ') then
    begin
      RetVal := '';
      if Length(Line) > 7 then
        RetVal := TScriptEngine.EvalExpr(Ctx, Trim(Copy(Line, 8, MaxInt)));
      Signal := fsReturn;
      Result.FreeData;
      Result := TCommandResult.Ok(RetVal);
      Exit;
    end;

    // let / set variable assignment: let x = <expr>
    if LowerLine.StartsWith('let ') or LowerLine.StartsWith('set ') then
    begin
      var Rest := Trim(Copy(Line, 5, MaxInt));
      var EqPos := Pos('=', Rest);
      if EqPos <= 1 then
      begin
        Result.FreeData;
        Exit(TCommandResult.Fail('Syntax error in assignment: ' + Line));
      end;
      var VarName := Trim(Copy(Rest, 1, EqPos - 1));
      var ExprStr := Trim(Copy(Rest, EqPos + 1, MaxInt));
      var Val := TScriptEngine.EvalExpr(Ctx, ExprStr);
      Ctx.SetVar(VarName, Val);
      Inc(I);
      Continue;
    end;

    if LowerLine.StartsWith('unset ') then
    begin
      Ctx.UnsetVar(Trim(Copy(Line, 7, MaxInt)));
      Inc(I);
      Continue;
    end;

    // inc / dec shorthand: inc counter [2]
    if LowerLine.StartsWith('inc ') or LowerLine.StartsWith('dec ') then
    begin
      var IsDec := LowerLine.StartsWith('dec ');
      var Parts := Trim(Copy(Line, 5, MaxInt)).Split([' '], TStringSplitOptions.ExcludeEmpty);
      if Length(Parts) >= 1 then
      begin
        var VName := Parts[0];
        var Step: Double := 1;
        if Length(Parts) >= 2 then IsNumericStr(TScriptEngine.EvalExpr(Ctx, Parts[1]), Step);
        if IsDec then Step := -Step;
        var Cur: Double := 0;
        IsNumericStr(Ctx.GetVar(VName), Cur);
        Ctx.SetVar(VName, NumToStr(Cur + Step));
      end;
      Inc(I);
      Continue;
    end;

    // assert <cond> [message]
    if LowerLine.StartsWith('assert ') then
    begin
      var Rest := Trim(Copy(Line, 8, MaxInt));
      var CondPart := Rest;
      var MsgPart := 'Assertion failed: ' + Rest;
      var SepPos := Pos(' -- ', Rest);
      if SepPos > 1 then
      begin
        CondPart := Trim(Copy(Rest, 1, SepPos - 1));
        MsgPart := Trim(Copy(Rest, SepPos + 4, MaxInt));
      end;
      if not TScriptEngine.EvalBool(Ctx, CondPart) then
      begin
        Result.FreeData;
        Exit(TCommandResult.Fail(MsgPart));
      end;
      Inc(I);
      Continue;
    end;

    // import <file.awsh>
    if LowerLine.StartsWith('import ') then
    begin
      var ImpPath := Trim(Copy(Line, 8, MaxInt)).Trim(['"', '''']);
      var ImpRes := TScriptEngine.RunFile(Ctx, ImpPath, nil, RenderOutput);
      try
        if not ImpRes.Success then
        begin
          Result.FreeData;
          Exit(TCommandResult.Fail('Import failed (' + ImpPath + '): ' + ImpRes.ErrorMessage));
        end;
      finally
        ImpRes.FreeData;
      end;
      Inc(I);
      Continue;
    end;

    // match <expr> / case <val> / default / end
    if LowerLine.StartsWith('match ') then
    begin
      var BlockEnd := FindMatchingEnd(Lines, I);
      var Subject := TScriptEngine.EvalExpr(Ctx, Trim(Copy(Line, 7, MaxInt)));
      var CaseVals := TList<string>.Create;
      var CaseIsDefault := TList<Boolean>.Create;
      var CaseStarts := TList<Integer>.Create;
      var CaseEnds := TList<Integer>.Create;
      try
        var Depth := 0;
        for var J := I + 1 to BlockEnd - 1 do
        begin
          var TJ := Trim(Lines[J]);
          var LJ := LowerCase(TJ);
          if TScriptEngine.IsBlockOpener(TJ) then Inc(Depth)
          else if TScriptEngine.IsBlockCloser(TJ) then Dec(Depth)
          else if (Depth = 0) and (LJ.StartsWith('case ') or (LJ = 'default')) then
          begin
            if CaseStarts.Count > 0 then CaseEnds.Add(J - 1);
            if LJ = 'default' then
            begin
              CaseVals.Add('');
              CaseIsDefault.Add(True);
            end
            else
            begin
              CaseVals.Add(TScriptEngine.EvalExpr(Ctx, Trim(Copy(TJ, 6, MaxInt))));
              CaseIsDefault.Add(False);
            end;
            CaseStarts.Add(J + 1);
          end;
        end;
        if CaseStarts.Count > 0 then CaseEnds.Add(BlockEnd - 1);

        for var CIdx := 0 to CaseStarts.Count - 1 do
        begin
          if CaseIsDefault[CIdx] or SameText(Subject, CaseVals[CIdx]) then
          begin
            Result.FreeData;
            Result := ExecBlock(Ctx, Lines, CaseStarts[CIdx], CaseEnds[CIdx], RenderOutput, Signal, RetVal, StopOnError, RecDepth + 1);
            Break;
          end;
        end;
      finally
        CaseEnds.Free;
        CaseStarts.Free;
        CaseIsDefault.Free;
        CaseVals.Free;
      end;
      if (Signal <> fsNone) or (StopOnError and not Result.Success) then Exit;
      I := BlockEnd + 1;
      Continue;
    end;

    // fn name(p1, p2) ... end
    if LowerLine.StartsWith('fn ') then
    begin
      var BlockEnd := FindMatchingEnd(Lines, I);
      var Header := Trim(Copy(Line, 4, MaxInt));
      var OpenP := Pos('(', Header);
      var CloseP := Pos(')', Header);
      var Fn: TScriptFunc;
      if (OpenP > 1) and (CloseP > OpenP) then
      begin
        Fn.Name := Trim(Copy(Header, 1, OpenP - 1));
        var ParamStr := Trim(Copy(Header, OpenP + 1, CloseP - OpenP - 1));
        if ParamStr <> '' then
        begin
          var RawP := ParamStr.Split([',']);
          SetLength(Fn.Params, Length(RawP));
          for var K := 0 to High(RawP) do Fn.Params[K] := Trim(RawP[K]);
        end;
      end
      else
      begin
        Fn.Name := Header;
        Fn.Params := nil;
      end;

      var BodyLen := Max(0, BlockEnd - I - 1);
      SetLength(Fn.Body, BodyLen);
      for var K := 0 to BodyLen - 1 do
        Fn.Body[K] := Lines[I + 1 + K];

      EnsureFuncs;
      GFunctions.AddOrSetValue(Fn.Name, Fn);
      I := BlockEnd + 1;
      Continue;
    end;

    // if / elif / else / end
    if LowerLine.StartsWith('if ') then
    begin
      var BlockEnd := FindMatchingEnd(Lines, I);
      // Collect top-level branches
      var BranchConds := TList<string>.Create;
      var BranchStarts := TList<Integer>.Create;
      var BranchEnds := TList<Integer>.Create;
      try
        BranchConds.Add(Trim(Copy(Line, 4, MaxInt)));
        BranchStarts.Add(I + 1);

        var Depth := 0;
        for var J := I + 1 to BlockEnd - 1 do
        begin
          var TJ := Trim(Lines[J]);
          var LJ := LowerCase(TJ);
          if TScriptEngine.IsBlockOpener(TJ) then Inc(Depth)
          else if TScriptEngine.IsBlockCloser(TJ) then Dec(Depth)
          else if (Depth = 0) and (LJ.StartsWith('elif ') or (LJ = 'else')) then
          begin
            BranchEnds.Add(J - 1);
            if LJ.StartsWith('elif ') then
              BranchConds.Add(Trim(Copy(TJ, 6, MaxInt)))
            else
              BranchConds.Add('true');
            BranchStarts.Add(J + 1);
          end;
        end;
        BranchEnds.Add(BlockEnd - 1);

        for var B := 0 to BranchConds.Count - 1 do
        begin
          if TScriptEngine.EvalBool(Ctx, BranchConds[B]) then
          begin
            Result.FreeData;
            Result := ExecBlock(Ctx, Lines, BranchStarts[B], BranchEnds[B], RenderOutput, Signal, RetVal, StopOnError, RecDepth + 1);
            Break;
          end;
        end;
      finally
        BranchEnds.Free;
        BranchStarts.Free;
        BranchConds.Free;
      end;

      if (Signal <> fsNone) or (StopOnError and not Result.Success) then Exit;
      I := BlockEnd + 1;
      Continue;
    end;

    // while <cond> ... end
    if LowerLine.StartsWith('while ') then
    begin
      var BlockEnd := FindMatchingEnd(Lines, I);
      var CondExpr := Trim(Copy(Line, 7, MaxInt));
      var Iters := 0;
      while TScriptEngine.EvalBool(Ctx, CondExpr) and not Ctx.ShouldExit do
      begin
        Inc(Iters);
        if Iters > MAX_LOOP_ITERS then
        begin
          Result.FreeData;
          Exit(TCommandResult.Fail('while loop exceeded safety limit (100000 iterations)'));
        end;
        Result.FreeData;
        Result := ExecBlock(Ctx, Lines, I + 1, BlockEnd - 1, RenderOutput, Signal, RetVal, StopOnError, RecDepth + 1);
        if StopOnError and not Result.Success then Exit;
        if Signal = fsBreak then begin Signal := fsNone; Break; end;
        if Signal = fsContinue then begin Signal := fsNone; Continue; end;
        if Signal = fsReturn then Exit;
      end;
      I := BlockEnd + 1;
      Continue;
    end;

    // for <var> in <range-or-list> ... end
    if LowerLine.StartsWith('for ') then
    begin
      var BlockEnd := FindMatchingEnd(Lines, I);
      var Rest := Trim(Copy(Line, 5, MaxInt));
      var InPos := Pos(' in ', LowerCase(Rest));
      if InPos <= 1 then
      begin
        Result.FreeData;
        Exit(TCommandResult.Fail('Syntax error in for loop (expected "for <var> in <expr>"): ' + Line));
      end;
      var LoopVar := Trim(Copy(Rest, 1, InPos - 1));
      var IterExpr := Trim(Copy(Rest, InPos + 4, MaxInt));

      var Items := TList<string>.Create;
      try
        var DotsPos := Pos('..', IterExpr);
        var StartNum, EndNum: Integer;
        var IsRange := (DotsPos > 1) and (Pos('$(', IterExpr) = 0) and (Pos('"', IterExpr) = 0) and (Pos('''', IterExpr) = 0) and
          TryStrToInt(Trim(TScriptEngine.EvalExpr(Ctx, Copy(IterExpr, 1, DotsPos - 1))), StartNum) and
          TryStrToInt(Trim(TScriptEngine.EvalExpr(Ctx, Copy(IterExpr, DotsPos + 2, MaxInt))), EndNum);
        if IsRange then
        begin
          if Abs(EndNum - StartNum) > MAX_LOOP_ITERS then
          begin
            Result.FreeData;
            Exit(TCommandResult.Fail('for range exceeded safety limit (100000 items)'));
          end;
          if StartNum <= EndNum then
            for var N := StartNum to EndNum do Items.Add(IntToStr(N))
          else
            for var N := StartNum downto EndNum do Items.Add(IntToStr(N));
        end
        else
        begin
          var RawVal := TScriptEngine.EvalExpr(Ctx, IterExpr);
          if Pos(#10, RawVal) > 0 then
            Items.AddRange(RawVal.Replace(#13#10, #10).Split([#10], TStringSplitOptions.ExcludeEmpty))
          else if Pos(',', RawVal) > 0 then
          begin
            for var Part in RawVal.Split([',']) do
              Items.Add(Trim(Part));
          end
          else if Trim(RawVal) <> '' then
            Items.AddRange(RawVal.Split([' ', #9], TStringSplitOptions.ExcludeEmpty));
        end;

        for var Item in Items do
        begin
          if Ctx.ShouldExit then Break;
          Ctx.SetVar(LoopVar, Item);
          Result.FreeData;
          Result := ExecBlock(Ctx, Lines, I + 1, BlockEnd - 1, RenderOutput, Signal, RetVal, StopOnError, RecDepth + 1);
          if StopOnError and not Result.Success then Exit;
          if Signal = fsBreak then begin Signal := fsNone; Break; end;
          if Signal = fsContinue then begin Signal := fsNone; Continue; end;
          if Signal = fsReturn then Exit;
        end;
      finally
        Items.Free;
      end;
      I := BlockEnd + 1;
      Continue;
    end;

    // try ... catch [errVar] ... end
    if (LowerLine = 'try') or LowerLine.StartsWith('try ') then
    begin
      var BlockEnd := FindMatchingEnd(Lines, I);
      var CatchIdx := -1;
      var ErrVarName := 'err';
      var Depth := 0;
      for var J := I + 1 to BlockEnd - 1 do
      begin
        var TJ := Trim(Lines[J]);
        var LJ := LowerCase(TJ);
        if TScriptEngine.IsBlockOpener(TJ) then Inc(Depth)
        else if TScriptEngine.IsBlockCloser(TJ) then Dec(Depth)
        else if (Depth = 0) and ((LJ = 'catch') or LJ.StartsWith('catch ')) then
        begin
          CatchIdx := J;
          if Length(TJ) > 6 then ErrVarName := Trim(Copy(TJ, 7, MaxInt));
          Break;
        end;
      end;

      var TryEnd := IfThen(CatchIdx > 0, CatchIdx - 1, BlockEnd - 1);
      var ErrMsg := '';
      var Failed := False;
      try
        Result.FreeData;
        Result := ExecBlock(Ctx, Lines, I + 1, TryEnd, RenderOutput, Signal, RetVal, True);
        if not Result.Success then
        begin
          Failed := True;
          ErrMsg := Result.ErrorMessage;
        end;
      except
        on E: Exception do
        begin
          Failed := True;
          ErrMsg := E.Message;
        end;
      end;

      if Failed and (CatchIdx > 0) then
      begin
        Ctx.SetVar(ErrVarName, ErrMsg);
        Ctx.LastExitCode := 0;
        Result.FreeData;
        Result := ExecBlock(Ctx, Lines, CatchIdx + 1, BlockEnd - 1, RenderOutput, Signal, RetVal);
      end;

      if Signal <> fsNone then Exit;
      I := BlockEnd + 1;
      Continue;
    end;

    // Check if calling a user-defined script function: myfunc arg1 arg2
    EnsureFuncs;
    var SpacePos := Pos(' ', Line);
    var FirstTok := IfThen(SpacePos > 0, Copy(Line, 1, SpacePos - 1), Line);
    var UF: TScriptFunc;
    if GFunctions.TryGetValue(FirstTok, UF) then
    begin
      var ArgStr := IfThen(SpacePos > 0, Trim(Copy(Line, SpacePos + 1, MaxInt)), '');
      var CallArgs: TArray<string>;
      if ArgStr <> '' then
      begin
        ArgStr := TScriptEngine.ExpandCmdSubst(Ctx, ArgStr);
        // Simple whitespace/quote split
        var Parsed := TList<string>.Create;
        try
          var P := 1;
          while P <= Length(ArgStr) do
          begin
            while (P <= Length(ArgStr)) and ArgStr[P].IsWhiteSpace do Inc(P);
            if P > Length(ArgStr) then Break;
            if (ArgStr[P] = '"') or (ArgStr[P] = '''') then
            begin
              var Q := ArgStr[P]; Inc(P);
              var S := P;
              while (P <= Length(ArgStr)) and (ArgStr[P] <> Q) do Inc(P);
              Parsed.Add(Copy(ArgStr, S, P - S));
              if P <= Length(ArgStr) then Inc(P);
            end
            else
            begin
              var S := P;
              while (P <= Length(ArgStr)) and not ArgStr[P].IsWhiteSpace do Inc(P);
              Parsed.Add(TScriptEngine.EvalExpr(Ctx, Copy(ArgStr, S, P - S)));
            end;
          end;
          CallArgs := Parsed.ToArray;
        finally
          Parsed.Free;
        end;
      end;

      // Bind named params
      for var K := 0 to High(UF.Params) do
        if K <= High(CallArgs) then Ctx.SetVar(UF.Params[K], CallArgs[K])
        else Ctx.SetVar(UF.Params[K], '');

      Result.FreeData;
      var FnSig: TFlowSignal;
      var FnRet: string;
      Result := ExecBlock(Ctx, UF.Body, 0, High(UF.Body), RenderOutput, FnSig, FnRet, StopOnError, RecDepth + 1);
      if StopOnError and not Result.Success then Exit;
      Inc(I);
      Continue;
    end;

    // Regular shell command line (with $(...) command substitution)
    var ExpandedLine := TScriptEngine.ExpandCmdSubst(Ctx, Line);
    Result.FreeData;
    Result := TShellEngine.ExecuteLine(Ctx, ExpandedLine, RenderOutput and (not StopOnError));
    if StopOnError and (not Result.Success) then
      Exit;
    if StopOnError and RenderOutput and (Result.TextOutput <> '') then
      TConsoleHelper.WriteOutLn(TrimRight(Result.TextOutput));
    Inc(I);
  end;
  except
    Result.FreeData;
    raise;
  end;
end;

class function TScriptEngine.RunSource(Ctx: TExecContext; const Source: string;
  const ScriptArgs: TArray<string>; RenderOutput: Boolean): TCommandResult;
var
  Lines: TArray<string>;
  Sig: TFlowSignal;
  RetVal: string;
  I: Integer;
begin
  // Bind positional args $1..$N and $#
  Ctx.SetVar('#', IntToStr(Length(ScriptArgs)));
  for I := 0 to High(ScriptArgs) do
    Ctx.SetVar(IntToStr(I + 1), ScriptArgs[I]);

  Lines := Source.Replace(#13#10, #10).Split([#10]);
  Result := ExecBlock(Ctx, Lines, 0, High(Lines), RenderOutput, Sig, RetVal);
end;

class function TScriptEngine.RunFile(Ctx: TExecContext; const FilePath: string;
  const ScriptArgs: TArray<string>; RenderOutput: Boolean): TCommandResult;
var
  FullPath: string;
begin
  FullPath := Ctx.ResolvePath(FilePath);
  if not TFile.Exists(FullPath) then
    Exit(TCommandResult.Fail('Script not found: ' + FullPath));
  Ctx.SetVar('0', FullPath);
  Result := RunSource(Ctx, TFile.ReadAllText(FullPath, TEncoding.UTF8), ScriptArgs, RenderOutput);
end;

initialization

finalization
  FreeAndNil(GFunctions);

end.
