unit uParser;

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, uTypes;

type
  TChainOp = (coNone, coAlways, coAnd, coOr);

  TSimpleCommand = record
    Args: TArray<string>;
    RedirectOut: string;
    RedirectAppend: Boolean;
    RedirectIn: string;
    MergeStderr: Boolean;
  end;

  TPipeline = record
    Stages: TArray<TSimpleCommand>;
    ChainOp: TChainOp; // Operator BEFORE this pipeline
  end;

  TShellParser = class
  private
    class function ExpandVars(const S: string; Ctx: TExecContext): string;
    class function Tokenize(const Line: string; Ctx: TExecContext): TArray<string>;
  public
    class function ParseLine(const Line: string; Ctx: TExecContext): TArray<TPipeline>;
  end;

implementation

uses
  System.Character;

const
  OP_PIPE      = #1'PIPE';
  OP_SEMI      = #1'SEMI';
  OP_AND       = #1'AND';
  OP_OR        = #1'OR';
  OP_REDIR_OUT = #1'OUT';
  OP_REDIR_APP = #1'APP';
  OP_REDIR_IN  = #1'IN';
  OP_MERGE_ERR = #1'2>&1';

class function TShellParser.ExpandVars(const S: string; Ctx: TExecContext): string;
var
  SB: TStringBuilder;
  I, Len, StartIdx: Integer;
  VarName, Val: string;
begin
  if (Pos('$', S) = 0) and (Pos('%', S) = 0) then
    Exit(S);

  SB := TStringBuilder.Create;
  try
    I := 1;
    Len := Length(S);
    while I <= Len do
    begin
      if (S[I] = '$') and (I < Len) then
      begin
        if S[I + 1] = '{' then
        begin
          StartIdx := I + 2;
          Inc(I, 2);
          while (I <= Len) and (S[I] <> '}') do
            Inc(I);
          VarName := Copy(S, StartIdx, I - StartIdx);
          if (I <= Len) and (S[I] = '}') then
            Inc(I);
          if VarName = '?' then
            Val := IntToStr(Ctx.LastExitCode)
          else
            Val := Ctx.GetVar(VarName);
          SB.Append(Val);
          Continue;
        end
        else if S[I + 1] = '?' then
        begin
          SB.Append(IntToStr(Ctx.LastExitCode));
          Inc(I, 2);
          Continue;
        end
        else if CharInSet(S[I + 1], ['0'..'9', '#']) then
        begin
          SB.Append(Ctx.GetVar(S[I + 1]));
          Inc(I, 2);
          Continue;
        end
        else if CharInSet(S[I + 1], ['A'..'Z', 'a'..'z', '_']) then
        begin
          StartIdx := I + 1;
          Inc(I);
          while (I <= Len) and CharInSet(S[I], ['A'..'Z', 'a'..'z', '0'..'9', '_']) do
            Inc(I);
          VarName := Copy(S, StartIdx, I - StartIdx);
          SB.Append(Ctx.GetVar(VarName));
          Continue;
        end;
      end
      else if (S[I] = '%') and (I < Len) then
      begin
        StartIdx := I + 1;
        var EndPos := Pos('%', S, StartIdx);
        if (EndPos > StartIdx) then
        begin
          VarName := Copy(S, StartIdx, EndPos - StartIdx);
          Val := Ctx.GetEnvVar(VarName);
          if Val <> '' then
          begin
            SB.Append(Val);
            I := EndPos + 1;
            Continue;
          end;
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

class function TShellParser.Tokenize(const Line: string; Ctx: TExecContext): TArray<string>;
var
  Tokens: TList<string>;
  Cur: TStringBuilder;
  HasToken: Boolean;
  I, Len: Integer;
  C: Char;

  procedure FlushToken;
  begin
    if HasToken then
    begin
      Tokens.Add(Cur.ToString);
      Cur.Clear;
      HasToken := False;
    end;
  end;

begin
  Tokens := TList<string>.Create;
  Cur := TStringBuilder.Create;
  try
    HasToken := False;
    I := 1;
    Len := Length(Line);

    while I <= Len do
    begin
      C := Line[I];

      // Comment at token boundary
      if (C = '#') and not HasToken then
        Break;

      // Whitespace
      if C.IsWhiteSpace then
      begin
        FlushToken;
        Inc(I);
        Continue;
      end;

      // Single-quoted literal (no var expansion)
      if C = '''' then
      begin
        HasToken := True;
        Inc(I);
        while (I <= Len) and (Line[I] <> '''') do
        begin
          Cur.Append(Line[I]);
          Inc(I);
        end;
        if (I <= Len) and (Line[I] = '''') then
          Inc(I);
        Continue;
      end;

      // Double-quoted string (with escapes & var expansion)
      if C = '"' then
      begin
        HasToken := True;
        Inc(I);
        var Inner := TStringBuilder.Create;
        try
          while (I <= Len) and (Line[I] <> '"') do
          begin
            if (Line[I] = '\') and (I < Len) and CharInSet(Line[I + 1], ['"', '\']) then
            begin
              Inc(I);
              Inner.Append(Line[I]);
            end
            else
              Inner.Append(Line[I]);
            Inc(I);
          end;
          if (I <= Len) and (Line[I] = '"') then
            Inc(I);
          Cur.Append(ExpandVars(Inner.ToString, Ctx));
        finally
          Inner.Free;
        end;
        Continue;
      end;

      // Operators
      if (C = '2') and (Copy(Line, I, 4) = '2>&1') and not HasToken then
      begin
        Tokens.Add(OP_MERGE_ERR);
        Inc(I, 4);
        Continue;
      end;

      if C = '|' then
      begin
        FlushToken;
        if (I < Len) and (Line[I + 1] = '|') then
        begin
          Tokens.Add(OP_OR);
          Inc(I, 2);
        end
        else
        begin
          Tokens.Add(OP_PIPE);
          Inc(I);
        end;
        Continue;
      end;

      if (C = '&') and (I < Len) and (Line[I + 1] = '&') then
      begin
        FlushToken;
        Tokens.Add(OP_AND);
        Inc(I, 2);
        Continue;
      end;

      if C = ';' then
      begin
        FlushToken;
        Tokens.Add(OP_SEMI);
        Inc(I);
        Continue;
      end;

      if C = '>' then
      begin
        FlushToken;
        if (I < Len) and (Line[I + 1] = '>') then
        begin
          Tokens.Add(OP_REDIR_APP);
          Inc(I, 2);
        end
        else
        begin
          Tokens.Add(OP_REDIR_OUT);
          Inc(I);
        end;
        Continue;
      end;

      if C = '<' then
      begin
        FlushToken;
        Tokens.Add(OP_REDIR_IN);
        Inc(I);
        Continue;
      end;

      // Regular unquoted character
      HasToken := True;
      var WordStart := I;
      while (I <= Len) and not Line[I].IsWhiteSpace and
            not CharInSet(Line[I], ['|', ';', '>', '<', '''', '"']) and
            not ((Line[I] = '&') and (I < Len) and (Line[I + 1] = '&')) do
        Inc(I);
      Cur.Append(ExpandVars(Copy(Line, WordStart, I - WordStart), Ctx));
    end;

    FlushToken;
    Result := Tokens.ToArray;
  finally
    Cur.Free;
    Tokens.Free;
  end;
end;

class function TShellParser.ParseLine(const Line: string; Ctx: TExecContext): TArray<TPipeline>;
var
  Tokens: TArray<string>;
  Pipelines: TList<TPipeline>;
  Stages: TList<TSimpleCommand>;
  CurArgs: TList<string>;
  CurCmd: TSimpleCommand;
  NextChain: TChainOp;
  I: Integer;
  Tok: string;

  procedure ResetCmd;
  begin
    CurArgs.Clear;
    CurCmd.Args := nil;
    CurCmd.RedirectOut := '';
    CurCmd.RedirectAppend := False;
    CurCmd.RedirectIn := '';
    CurCmd.MergeStderr := False;
  end;

  procedure FinishStage;
  begin
    if CurArgs.Count > 0 then
    begin
      CurCmd.Args := CurArgs.ToArray;
      Stages.Add(CurCmd);
      ResetCmd;
    end;
  end;

  procedure FinishPipeline(ANextOp: TChainOp);
  var
    P: TPipeline;
  begin
    FinishStage;
    if Stages.Count > 0 then
    begin
      P.Stages := Stages.ToArray;
      P.ChainOp := NextChain;
      Pipelines.Add(P);
      Stages.Clear;
    end;
    NextChain := ANextOp;
  end;

begin
  Tokens := Tokenize(Line, Ctx);
  if Length(Tokens) = 0 then
    Exit(nil);

  Pipelines := TList<TPipeline>.Create;
  Stages := TList<TSimpleCommand>.Create;
  CurArgs := TList<string>.Create;
  try
    NextChain := coNone;
    ResetCmd;

    I := 0;
    while I < Length(Tokens) do
    begin
      Tok := Tokens[I];
      if Tok = OP_PIPE then
        FinishStage
      else if Tok = OP_SEMI then
        FinishPipeline(coAlways)
      else if Tok = OP_AND then
        FinishPipeline(coAnd)
      else if Tok = OP_OR then
        FinishPipeline(coOr)
      else if Tok = OP_MERGE_ERR then
        CurCmd.MergeStderr := True
      else if (Tok = OP_REDIR_OUT) or (Tok = OP_REDIR_APP) then
      begin
        if (I + 1 < Length(Tokens)) and not Tokens[I + 1].StartsWith(#1) then
        begin
          Inc(I);
          CurCmd.RedirectOut := Tokens[I];
          CurCmd.RedirectAppend := (Tok = OP_REDIR_APP);
        end;
      end
      else if Tok = OP_REDIR_IN then
      begin
        if (I + 1 < Length(Tokens)) and not Tokens[I + 1].StartsWith(#1) then
        begin
          Inc(I);
          CurCmd.RedirectIn := Tokens[I];
        end;
      end
      else
        CurArgs.Add(Tok);

      Inc(I);
    end;

    FinishPipeline(coNone);
    Result := Pipelines.ToArray;
  finally
    CurArgs.Free;
    Stages.Free;
    Pipelines.Free;
  end;
end;

end.
