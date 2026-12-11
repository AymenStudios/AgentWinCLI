unit uConsole;

interface

uses
  System.SysUtils, System.Classes, System.JSON, uTypes;

const
  ANSI_RESET   = #27'[0m';
  ANSI_BOLD    = #27'[1m';
  ANSI_DIM     = #27'[2m';
  ANSI_RED     = #27'[31m';
  ANSI_GREEN   = #27'[32m';
  ANSI_YELLOW  = #27'[33m';
  ANSI_BLUE    = #27'[34m';
  ANSI_MAGENTA = #27'[35m';
  ANSI_CYAN    = #27'[36m';
  ANSI_GRAY    = #27'[90m';

type
  TConsoleHelper = class
  private
    class var FColorEnabled: Boolean;
    class var FStdoutRedirected: Boolean;
    class var FInteractiveShell: Boolean;
    class var FCtrlCPressed: Boolean;
    class procedure WriteAllBytes(Handle: THandle; const Bytes: TBytes);
  public
    class procedure InitConsole;
    class function IsStdoutRedirected: Boolean;
    class function IsStdinRedirected: Boolean;
    class function ReadAllStdin: string;
    class function ReadInteractiveLine(out Line: string; out WasCtrlC: Boolean): Boolean;
    class function ConsumeCtrlC: Boolean;
    class procedure ClearScreen;

    class function Colorize(const Text, AnsiCode: string; NoColor: Boolean = False): string;
    class procedure WriteOut(const S: string);
    class procedure WriteOutLn(const S: string = '');
    class procedure WriteErrLn(const S: string);

    class function RenderTable(const Headers: TArray<string>;
      const Rows: TArray<TArray<string>>; NoColor: Boolean = False): string;
    class function RenderResult(const Res: TCommandResult; Format: TOutputFormat;
      NoColor: Boolean = False; PrettyJson: Boolean = True): string;

    class property ColorEnabled: Boolean read FColorEnabled write FColorEnabled;
    class property InteractiveShell: Boolean read FInteractiveShell write FInteractiveShell;
    class property CtrlCPressed: Boolean read FCtrlCPressed write FCtrlCPressed;
  end;

implementation

uses
  Winapi.Windows, System.Math, System.StrUtils;

const
  ENABLE_VIRTUAL_TERMINAL_PROCESSING = $0004;

function ConsoleCtrlHandler(CtrlType: DWORD): BOOL; stdcall;
begin
  if (CtrlType = CTRL_C_EVENT) or (CtrlType = CTRL_BREAK_EVENT) then
  begin
    TConsoleHelper.CtrlCPressed := True;
    if TConsoleHelper.InteractiveShell then
    begin
      // Absorb Ctrl+C in interactive REPL so awcli stays alive while child processes stop
      Result := True;
      Exit;
    end;
  end;
  Result := False;
end;

class procedure TConsoleHelper.InitConsole;
var
  HOut: THandle;
  Mode: DWORD;
begin
  SetConsoleOutputCP(CP_UTF8);
  SetConsoleCP(CP_UTF8);
  SetConsoleCtrlHandler(@ConsoleCtrlHandler, True);

  FColorEnabled := False;
  FStdoutRedirected := True;
  HOut := GetStdHandle(STD_OUTPUT_HANDLE);
  if (HOut <> INVALID_HANDLE_VALUE) and GetConsoleMode(HOut, Mode) then
  begin
    FStdoutRedirected := False;
    if SetConsoleMode(HOut, Mode or ENABLE_VIRTUAL_TERMINAL_PROCESSING) then
      FColorEnabled := True;
  end;
end;

class function TConsoleHelper.ConsumeCtrlC: Boolean;
begin
  Result := FCtrlCPressed;
  FCtrlCPressed := False;
end;

class function TConsoleHelper.ReadInteractiveLine(out Line: string;
  out WasCtrlC: Boolean): Boolean;
var
  HIn: THandle;
  Mode: DWORD;
  Buf: array[0..1023] of WideChar;
  CharsRead: DWORD;
  SB: TStringBuilder;
  Chunk: string;
begin
  Line := '';
  WasCtrlC := False;
  HIn := GetStdHandle(STD_INPUT_HANDLE);

  // If stdin is piped (e.g., VS Code debugger or redirected script), use standard ReadLn
  if (HIn = INVALID_HANDLE_VALUE) or not GetConsoleMode(HIn, Mode) then
  begin
    if Eof(Input) then Exit(False);
    ReadLn(Line);
    Exit(True);
  end;

  SB := TStringBuilder.Create;
  try
    while True do
    begin
      CharsRead := 0;
      if not ReadConsoleW(HIn, @Buf[0], Length(Buf), CharsRead, nil) then
      begin
        if (GetLastError = ERROR_OPERATION_ABORTED) or ConsumeCtrlC then
        begin
          WasCtrlC := True;
          Exit(True);
        end;
        Exit(False);
      end;

      if CharsRead = 0 then
      begin
        if ConsumeCtrlC then
        begin
          WasCtrlC := True;
          Exit(True);
        end;
        Exit(False);
      end;

      SetString(Chunk, PWideChar(@Buf[0]), Integer(CharsRead));
      SB.Append(Chunk);
      if Pos(#10, Chunk) > 0 then
        Break;
    end;
    Line := SB.ToString.TrimRight([#13, #10]);
    Result := True;
  finally
    SB.Free;
  end;
end;

class function TConsoleHelper.IsStdoutRedirected: Boolean;
var
  HOut: THandle;
  Mode: DWORD;
begin
  HOut := GetStdHandle(STD_OUTPUT_HANDLE);
  Result := (HOut = INVALID_HANDLE_VALUE) or not GetConsoleMode(HOut, Mode);
end;

class function TConsoleHelper.IsStdinRedirected: Boolean;
var
  HIn: THandle;
  Mode: DWORD;
begin
  HIn := GetStdHandle(STD_INPUT_HANDLE);
  Result := (HIn <> INVALID_HANDLE_VALUE) and (GetFileType(HIn) <> FILE_TYPE_CHAR) and
            not GetConsoleMode(HIn, Mode);
end;

class function TConsoleHelper.ReadAllStdin: string;
var
  HIn: THandle;
  Buf: TBytes;
  BytesRead: DWORD;
  MS: TMemoryStream;
begin
  Result := '';
  HIn := GetStdHandle(STD_INPUT_HANDLE);
  if HIn = INVALID_HANDLE_VALUE then
    Exit;
  MS := TMemoryStream.Create;
  try
    SetLength(Buf, 8192);
    while ReadFile(HIn, Buf[0], Length(Buf), BytesRead, nil) and (BytesRead > 0) do
      MS.WriteBuffer(Buf[0], BytesRead);
    if MS.Size > 0 then
    begin
      SetLength(Buf, MS.Size);
      MS.Position := 0;
      MS.ReadBuffer(Buf[0], MS.Size);
      Result := TEncoding.UTF8.GetString(Buf);
    end;
  finally
    MS.Free;
  end;
end;

class procedure TConsoleHelper.ClearScreen;
begin
  if FColorEnabled and not IsStdoutRedirected then
    WriteOut(#27'[2J'#27'[H')
  else
  begin
    var HOut := GetStdHandle(STD_OUTPUT_HANDLE);
    var CSBI: TConsoleScreenBufferInfo;
    var Written: DWORD;
    var Origin: TCoord;
    Origin.X := 0;
    Origin.Y := 0;
    if GetConsoleScreenBufferInfo(HOut, CSBI) then
    begin
      var Cells := CSBI.dwSize.X * CSBI.dwSize.Y;
      FillConsoleOutputCharacter(HOut, ' ', Cells, Origin, Written);
      FillConsoleOutputAttribute(HOut, CSBI.wAttributes, Cells, Origin, Written);
      SetConsoleCursorPosition(HOut, Origin);
    end;
  end;
end;

class function TConsoleHelper.Colorize(const Text, AnsiCode: string; NoColor: Boolean): string;
begin
  if NoColor or not FColorEnabled or FStdoutRedirected then
    Result := Text
  else
    Result := AnsiCode + Text + ANSI_RESET;
end;

class procedure TConsoleHelper.WriteAllBytes(Handle: THandle; const Bytes: TBytes);
var
  Offset, Total: Integer;
  Written: DWORD;
begin
  Total := Length(Bytes);
  Offset := 0;
  while Offset < Total do
  begin
    Written := 0;
    if (not WriteFile(Handle, Bytes[Offset], DWORD(Total - Offset), Written, nil)) or (Written = 0) then
      Break;
    Inc(Offset, Integer(Written));
  end;
end;

class procedure TConsoleHelper.WriteOut(const S: string);
var
  Bytes: TBytes;
  HOut: THandle;
begin
  if S = '' then Exit;
  Bytes := TEncoding.UTF8.GetBytes(S);
  HOut := GetStdHandle(STD_OUTPUT_HANDLE);
  WriteAllBytes(HOut, Bytes);
end;

class procedure TConsoleHelper.WriteOutLn(const S: string);
begin
  WriteOut(S + sLineBreak);
end;

class procedure TConsoleHelper.WriteErrLn(const S: string);
var
  Bytes: TBytes;
  HErr: THandle;
begin
  Bytes := TEncoding.UTF8.GetBytes(S + sLineBreak);
  HErr := GetStdHandle(STD_ERROR_HANDLE);
  WriteAllBytes(HErr, Bytes);
end;

function VisibleLen(const S: string): Integer;
var
  I, L: Integer;
  InEsc: Boolean;
begin
  Result := 0;
  InEsc := False;
  L := Length(S);
  for I := 1 to L do
  begin
    if S[I] = #27 then
      InEsc := True
    else if InEsc then
    begin
      if S[I] = 'm' then InEsc := False;
    end
    else
      Inc(Result);
  end;
end;

class function TConsoleHelper.RenderTable(const Headers: TArray<string>;
  const Rows: TArray<TArray<string>>; NoColor: Boolean): string;
var
  Widths: TArray<Integer>;
  Col, RowIdx, Pad: Integer;
  SB: TStringBuilder;
  Cell: string;
begin
  if Length(Headers) = 0 then
    Exit('');

  SetLength(Widths, Length(Headers));
  for Col := 0 to High(Headers) do
    Widths[Col] := VisibleLen(Headers[Col]);

  for RowIdx := 0 to High(Rows) do
    for Col := 0 to Min(High(Rows[RowIdx]), High(Widths)) do
      Widths[Col] := Max(Widths[Col], VisibleLen(Rows[RowIdx][Col]));

  SB := TStringBuilder.Create;
  try
    // Header line
    for Col := 0 to High(Headers) do
    begin
      if Col > 0 then SB.Append('  ');
      Cell := Headers[Col].PadRight(Widths[Col]);
      SB.Append(Colorize(Cell, ANSI_BOLD + ANSI_CYAN, NoColor));
    end;
    SB.AppendLine;

    // Separator line
    for Col := 0 to High(Headers) do
    begin
      if Col > 0 then SB.Append('  ');
      SB.Append(Colorize(StringOfChar('-', Widths[Col]), ANSI_GRAY, NoColor));
    end;
    SB.AppendLine;

    // Data rows
    for RowIdx := 0 to High(Rows) do
    begin
      for Col := 0 to High(Headers) do
      begin
        if Col > 0 then SB.Append('  ');
        if Col <= High(Rows[RowIdx]) then
          Cell := Rows[RowIdx][Col]
        else
          Cell := '';
        SB.Append(Cell);
        if Col < High(Headers) then
        begin
          Pad := Widths[Col] - VisibleLen(Cell);
          if Pad > 0 then SB.Append(StringOfChar(' ', Pad));
        end;
      end;
      SB.AppendLine;
    end;

    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

class function TConsoleHelper.RenderResult(const Res: TCommandResult;
  Format: TOutputFormat; NoColor: Boolean; PrettyJson: Boolean): string;
var
  Envelope: TJSONObject;
  Arr: TJSONArray;
  Item: TJSONValue;
  SB: TStringBuilder;
begin
  if Format = ofJson then
  begin
    Envelope := TJSONObject.Create;
    var DataPair: TJSONPair := nil;
    try
      Envelope.AddPair('ok', TJSONBool.Create(Res.Success));
      Envelope.AddPair('exitCode', TJSONNumber.Create(Res.ExitCode));
      if Res.Message <> '' then
        Envelope.AddPair('message', Res.Message);
      if Res.ErrorMessage <> '' then
        Envelope.AddPair('error', Res.ErrorMessage);
      if Res.JsonData <> nil then
      begin
        DataPair := TJSONPair.Create('data', Res.JsonData);
        Envelope.AddPair(DataPair);
      end
      else if Res.TextOutput <> '' then
        Envelope.AddPair('output', Res.TextOutput);

      if PrettyJson then
        Result := Envelope.Format(2)
      else
        Result := Envelope.ToJSON;
    finally
      if DataPair <> nil then
      begin
        Envelope.RemovePair('data');
        DataPair.JsonValue := nil;
        DataPair.Free;
      end;
      Envelope.Free;
    end;
    Exit;
  end;

  if Format = ofNdJson then
  begin
    if (Res.JsonData <> nil) and (Res.JsonData is TJSONArray) then
    begin
      Arr := TJSONArray(Res.JsonData);
      SB := TStringBuilder.Create;
      try
        for Item in Arr do
          SB.AppendLine(Item.ToJSON);
        Result := SB.ToString;
      finally
        SB.Free;
      end;
      Exit;
    end;
    Exit(RenderResult(Res, ofJson, NoColor, False));
  end;

  // Plain / Table / Auto
  if not Res.Success then
  begin
    Result := Colorize('Error: ', ANSI_BOLD + ANSI_RED, NoColor) + Res.ErrorMessage;
    Exit;
  end;

  if Res.TextOutput <> '' then
    Result := Res.TextOutput
  else if Res.Message <> '' then
    Result := Res.Message
  else if Res.JsonData <> nil then
    Result := Res.JsonData.Format(2)
  else
    Result := '';
end;

end.
