unit uCmdUi;

interface

procedure RegisterUiCommands;

implementation

uses
  System.SysUtils, System.Classes, System.IOUtils, System.JSON,
  System.Generics.Collections, System.StrUtils, System.Math, System.UITypes,
  Winapi.Windows, Winapi.Messages, Winapi.DwmApi, Winapi.UxTheme,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Dialogs,
  Vcl.Grids, Vcl.Graphics, Vcl.CheckLst, Vcl.ComCtrls,
  Vcl.Imaging.pngimage, Vcl.Imaging.jpeg, Vcl.Imaging.GIFImg,
  uTypes, uConsole, uShell;

const
  // Modern Windows 11 Fluent Dark Palette (BGR TColor format)
  CLR_BG       = TColor($001F1612); // #12161F Deep Slate
  CLR_SURFACE  = TColor($002B201A); // #1A202B Elevated Card
  CLR_INPUT    = TColor($00382B22); // #222B38 Input Surface
  CLR_BORDER   = TColor($00554133); // #334155 Subtle Border
  CLR_TEXT     = TColor($00F0E8E2); // #E2E8F0 Crisp Light Text
  CLR_MUTED    = TColor($00B8A394); // #94A3B8 Muted Slate
  CLR_ACCENT   = TColor($00F8BD38); // #38BDF8 Sky Cyan
  CLR_ACCENT_H = TColor($00EEB20E); // #0EB2EE Hover Cyan
  CLR_SUCCESS  = TColor($0081B910); // #10B981 Emerald
  CLR_WARN     = TColor($000B9EF5); // #F59E0B Amber
  CLR_ERROR    = TColor($004444EF); // #EF4444 Rose Red

  DWMWA_USE_IMMERSIVE_DARK_MODE = 20;
  DWMWA_WINDOW_CORNER_PREFERENCE = 33;
  DWMWA_BORDER_COLOR = 34;
  DWMWCP_ROUND = 2;

function SemanticAccent(const Kind: string): TColor;
var
  K: string;
begin
  K := LowerCase(Trim(Kind));
  if (K = 'success') or (K = 'ok') then Exit(CLR_SUCCESS);
  if (K = 'warn') or (K = 'warning') then Exit(CLR_WARN);
  if (K = 'error') or (K = 'fail') or (K = 'danger') then Exit(CLR_ERROR);
  Result := CLR_ACCENT;
end;

type
  TModernUx = class
  public
    procedure OnFormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure OnEditorKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure OnInputEnter(Sender: TObject);
    procedure OnInputExit(Sender: TObject);
    procedure OnDrawGridCell(Sender: TObject; ACol, ARow: LongInt;
      Rect: TRect; State: TGridDrawState);
  end;

var
  GModernUx: TModernUx = nil;

function ModernUx: TModernUx;
begin
  if GModernUx = nil then GModernUx := TModernUx.Create;
  Result := GModernUx;
end;

procedure TModernUx.OnFormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if (Sender is TForm) then
  begin
    if Key = VK_ESCAPE then
    begin
      Key := 0;
      TForm(Sender).ModalResult := mrCancel;
    end
    else if (Key = VK_RETURN) and (TForm(Sender).Tag = 1) then
    begin
      Key := 0;
      TForm(Sender).ModalResult := mrOk;
    end;
  end;
end;

procedure TModernUx.OnEditorKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if (Sender is TForm) then
  begin
    if Key = VK_ESCAPE then
    begin
      Key := 0;
      TForm(Sender).ModalResult := mrCancel;
    end
    else if (Key = Ord('S')) and (ssCtrl in Shift) then
    begin
      Key := 0;
      TForm(Sender).ModalResult := mrOk;
    end;
  end;
end;

procedure TModernUx.OnInputEnter(Sender: TObject);
begin
  if (Sender is TControl) and (TControl(Sender).Parent <> nil) and
     (TControl(Sender).Parent.Parent is TPanel) then
    TPanel(TControl(Sender).Parent.Parent).Color := CLR_ACCENT;
end;

procedure TModernUx.OnInputExit(Sender: TObject);
begin
  if (Sender is TControl) and (TControl(Sender).Parent <> nil) and
     (TControl(Sender).Parent.Parent is TPanel) then
    TPanel(TControl(Sender).Parent.Parent).Color := CLR_BORDER;
end;

procedure TModernUx.OnDrawGridCell(Sender: TObject; ACol, ARow: LongInt;
  Rect: TRect; State: TGridDrawState);
var
  Grid: TStringGrid;
  BgCol, FgCol: TColor;
  Txt: string;
  R: TRect;
begin
  Grid := TStringGrid(Sender);
  if gdFixed in State then
  begin
    BgCol := CLR_SURFACE;
    FgCol := CLR_ACCENT;
    Grid.Canvas.Font.Style := [fsBold];
  end
  else if gdSelected in State then
  begin
    BgCol := TColor($004F351E); // Subtle deep sky-slate selection
    FgCol := CLR_TEXT;
    Grid.Canvas.Font.Style := [];
  end
  else
  begin
    if (ARow mod 2) = 0 then BgCol := CLR_BG else BgCol := TColor($00251C16);
    FgCol := CLR_TEXT;
    Grid.Canvas.Font.Style := [];
  end;

  Grid.Canvas.Brush.Color := BgCol;
  Grid.Canvas.FillRect(Rect);
  Grid.Canvas.Pen.Color := CLR_BORDER;
  Grid.Canvas.MoveTo(Rect.Left, Rect.Bottom - 1);
  Grid.Canvas.LineTo(Rect.Right, Rect.Bottom - 1);

  Grid.Canvas.Font.Color := FgCol;
  Txt := Grid.Cells[ACol, ARow];
  R := Rect;
  InflateRect(R, -8, -4);
  DrawText(Grid.Canvas.Handle, PChar(Txt), Length(Txt), R,
    DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);
end;

procedure AddStatusFooter(Frm: TForm; const HintText: string);
var
  Bar: TPanel;
  Lbl: TLabel;
begin
  Bar := TPanel.Create(Frm);
  Bar.Parent := Frm;
  Bar.Align := alBottom;
  Bar.Height := 26;
  Bar.BevelOuter := bvNone;
  Bar.ParentBackground := False;
  Bar.Color := CLR_BG;

  Lbl := TLabel.Create(Frm);
  Lbl.Parent := Bar;
  Lbl.Caption := HintText;
  Lbl.Font.Name := 'Segoe UI';
  Lbl.Font.Size := 8;
  Lbl.Font.Color := CLR_MUTED;
  Lbl.SetBounds(12, 5, Frm.Width - 24, 18);
end;

procedure ApplyModernWindow(Frm: TForm; AccentBorder: TColor = CLR_BORDER);
var
  DarkVal: BOOL;
  CornerPref: DWORD;
  BorderCol: COLORREF;
begin
  Frm.Color := CLR_BG;
  Frm.Font.Name := 'Segoe UI';
  Frm.Font.Size := 10;
  Frm.Font.Color := CLR_TEXT;
  Frm.KeyPreview := True;
  Frm.OnKeyDown := ModernUx.OnFormKeyDown;
  try
    Frm.Icon.LoadFromResourceName(HInstance, 'MAINICON');
  except
  end;
  Frm.HandleNeeded;

  DarkVal := True;
  DwmSetWindowAttribute(Frm.Handle, DWMWA_USE_IMMERSIVE_DARK_MODE, @DarkVal, SizeOf(DarkVal));
  CornerPref := DWMWCP_ROUND;
  DwmSetWindowAttribute(Frm.Handle, DWMWA_WINDOW_CORNER_PREFERENCE, @CornerPref, SizeOf(CornerPref));
  BorderCol := ColorToRGB(AccentBorder);
  DwmSetWindowAttribute(Frm.Handle, DWMWA_BORDER_COLOR, @BorderCol, SizeOf(BorderCol));
end;

type
  TModernButton = class(TPanel)
  private
    FBaseColor: TColor;
    FHoverColor: TColor;
    FModalRes: TModalResult;
    FTargetForm: TForm;
    procedure HandleEnter(Sender: TObject);
    procedure HandleLeave(Sender: TObject);
    procedure HandleClick(Sender: TObject);
  public
    constructor CreateModern(AOwner: TComponent; AParent: TWinControl;
      const ACaption: string; ALeft, ATop, AWidth, AHeight: Integer;
      APrimary: Boolean; AModalRes: TModalResult; AForm: TForm);
  end;

constructor TModernButton.CreateModern(AOwner: TComponent; AParent: TWinControl;
  const ACaption: string; ALeft, ATop, AWidth, AHeight: Integer;
  APrimary: Boolean; AModalRes: TModalResult; AForm: TForm);
begin
  inherited Create(AOwner);
  Parent := AParent;
  SetBounds(ALeft, ATop, AWidth, AHeight);
  Caption := ACaption;
  BevelOuter := bvNone;
  ParentBackground := False;
  Cursor := crHandPoint;
  FModalRes := AModalRes;
  FTargetForm := AForm;

  if APrimary then
  begin
    FBaseColor := CLR_ACCENT;
    FHoverColor := CLR_ACCENT_H;
    Font.Color := CLR_BG;
    Font.Style := [fsBold];
  end
  else
  begin
    FBaseColor := CLR_INPUT;
    FHoverColor := CLR_BORDER;
    Font.Color := CLR_TEXT;
    Font.Style := [];
  end;
  Color := FBaseColor;
  Font.Name := 'Segoe UI';
  Font.Size := 9;
  OnMouseEnter := HandleEnter;
  OnMouseLeave := HandleLeave;
  OnClick := HandleClick;
end;

procedure TModernButton.HandleEnter(Sender: TObject);
begin
  Color := FHoverColor;
end;

procedure TModernButton.HandleLeave(Sender: TObject);
begin
  Color := FBaseColor;
end;

procedure TModernButton.HandleClick(Sender: TObject);
begin
  if (FTargetForm <> nil) and (FModalRes <> mrNone) then
    FTargetForm.ModalResult := FModalRes;
end;

var
  GVclInitialized: Boolean = False;

procedure EnsureVclInit;
begin
  if not GVclInitialized then
  begin
    Application.Initialize;
    GVclInitialized := True;
  end;
end;

type
  TPickerController = class
  public
    AllItems: TArray<string>;
    SearchEdit: TEdit;
    ListBox: TListBox;
    Form: TForm;
    procedure OnSearchChange(Sender: TObject);
    procedure OnSearchKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure OnListDblClick(Sender: TObject);
    procedure OnDrawItem(Control: TWinControl; Index: Integer; Rect: TRect; State: TOwnerDrawState);
  end;

procedure TPickerController.OnSearchChange(Sender: TObject);
var
  Q, Item: string;
begin
  Q := LowerCase(Trim(SearchEdit.Text));
  ListBox.Items.BeginUpdate;
  try
    ListBox.Items.Clear;
    for Item in AllItems do
      if (Q = '') or (Pos(Q, LowerCase(Item)) > 0) then
        ListBox.Items.Add(Item);
    if ListBox.Items.Count > 0 then
      ListBox.ItemIndex := 0;
  finally
    ListBox.Items.EndUpdate;
  end;
end;

procedure TPickerController.OnSearchKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_DOWN then
  begin
    Key := 0;
    if ListBox.ItemIndex < ListBox.Items.Count - 1 then
      ListBox.ItemIndex := ListBox.ItemIndex + 1;
  end
  else if Key = VK_UP then
  begin
    Key := 0;
    if ListBox.ItemIndex > 0 then
      ListBox.ItemIndex := ListBox.ItemIndex - 1;
  end
  else if Key = VK_RETURN then
  begin
    Key := 0;
    if ListBox.ItemIndex >= 0 then
      Form.ModalResult := mrOk;
  end;
end;

procedure TPickerController.OnListDblClick(Sender: TObject);
begin
  if ListBox.ItemIndex >= 0 then
    Form.ModalResult := mrOk;
end;

procedure TPickerController.OnDrawItem(Control: TWinControl; Index: Integer;
  Rect: TRect; State: TOwnerDrawState);
var
  LB: TListBox;
  R: TRect;
  Txt: string;
begin
  LB := TListBox(Control);
  if odSelected in State then
  begin
    LB.Canvas.Brush.Color := TColor($004A321D);
    LB.Canvas.FillRect(Rect);
    // Crisp 3px sky-cyan left active indicator
    LB.Canvas.Brush.Color := CLR_ACCENT;
    LB.Canvas.FillRect(TRect.Create(Rect.Left, Rect.Top + 4, Rect.Left + 3, Rect.Bottom - 4));
    LB.Canvas.Font.Color := clWhite;
    LB.Canvas.Font.Style := [fsBold];
  end
  else
  begin
    LB.Canvas.Brush.Color := LB.Color;
    LB.Canvas.FillRect(Rect);
    LB.Canvas.Font.Color := CLR_TEXT;
    LB.Canvas.Font.Style := [];
  end;

  LB.Canvas.Brush.Style := bsClear;
  Txt := LB.Items[Index];
  R := Rect;
  R.Left := R.Left + 14;
  R.Right := R.Right - 10;
  DrawText(LB.Canvas.Handle, PChar(Txt), Length(Txt), R,
    DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);
end;

type
  TToastController = class
  public
    Form: TForm;
    ProgressBar: TPanel;
    StartTick: UInt64;
    DurationMs: Cardinal;
    Closing: Boolean;
    procedure OnTimerTick(Sender: TObject);
    procedure OnAnimTick(Sender: TObject);
    procedure OnClickClose(Sender: TObject);
  end;

procedure TToastController.OnTimerTick(Sender: TObject);
begin
  Form.Close;
end;

procedure TToastController.OnAnimTick(Sender: TObject);
var
  Elapsed: UInt64;
  RemainFrac: Double;
begin
  if Closing then
  begin
    if Form.AlphaBlendValue <= 24 then
      Form.Close
    else
      Form.AlphaBlendValue := Form.AlphaBlendValue - 24;
    Exit;
  end;

  // Smooth fade-in
  if Form.AlphaBlendValue < 246 then
    Form.AlphaBlendValue := Min(248, Form.AlphaBlendValue + 32);

  Elapsed := GetTickCount64 - StartTick;
  if Elapsed >= DurationMs then
  begin
    Closing := True;
    Exit;
  end;

  if ProgressBar <> nil then
  begin
    RemainFrac := 1.0 - (Elapsed / DurationMs);
    ProgressBar.Width := Max(0, Round(Form.ClientWidth * RemainFrac));
  end;
end;

procedure TToastController.OnClickClose(Sender: TObject);
begin
  Closing := True;
end;

type
  TTableFilterController = class
  public
    Headers: TArray<string>;
    AllRows: TArray<TArray<string>>;
    SearchEdit: TEdit;
    Grid: TStringGrid;
    StatusLbl: TLabel;
    procedure OnFilterChange(Sender: TObject);
  end;

procedure TTableFilterController.OnFilterChange(Sender: TObject);
var
  Q: string;
  Filtered: TList<TArray<string>>;
  R, C: Integer;
  Match: Boolean;
begin
  Q := LowerCase(Trim(SearchEdit.Text));
  Filtered := TList<TArray<string>>.Create;
  try
    for R := 0 to High(AllRows) do
    begin
      if Q = '' then
        Match := True
      else
      begin
        Match := False;
        for C := 0 to High(AllRows[R]) do
          if Pos(Q, LowerCase(AllRows[R][C])) > 0 then
          begin
            Match := True;
            Break;
          end;
      end;
      if Match then Filtered.Add(AllRows[R]);
    end;

    Grid.ColCount := Max(1, Length(Headers));
    Grid.RowCount := Max(2, Filtered.Count + 1);
    Grid.FixedRows := 1;
    for C := 0 to High(Headers) do
      Grid.Cells[C, 0] := Headers[C];
    if Filtered.Count = 0 then
    begin
      for C := 0 to Grid.ColCount - 1 do Grid.Cells[C, 1] := '';
    end
    else
      for R := 0 to Filtered.Count - 1 do
        for C := 0 to Min(High(Filtered[R]), Grid.ColCount - 1) do
          Grid.Cells[C, R + 1] := Filtered[R][C];

    if StatusLbl <> nil then
      StatusLbl.Caption := Format('Showing %d of %d rows  |  Esc to close', [Filtered.Count, Length(AllRows)]);
  finally
    Filtered.Free;
  end;
end;

type
  TLogTailController = class
  public
    FilePath: string;
    Memo: TMemo;
    Paused: Boolean;
    LastSize: Int64;
    BtnPause: TModernButton;
    procedure OnTick(Sender: TObject);
    procedure OnTogglePause(Sender: TObject);
  end;

procedure TLogTailController.OnTick(Sender: TObject);
var
  FS: TFileStream;
  Sz, Delta: Int64;
  Buf: TBytes;
  Chunk: string;
begin
  if Paused or not TFile.Exists(FilePath) then Exit;
  try
    FS := TFileStream.Create(FilePath, fmOpenRead or fmShareDenyNone);
    try
      Sz := FS.Size;
      if Sz = LastSize then Exit;
      if (LastSize < 0) or (Sz < LastSize) then
      begin
        // Initial load or log truncated/rotated
        LastSize := 0;
        Memo.Clear;
      end;
      Delta := Sz - LastSize;
      if Delta > 0 then
      begin
        // Cap single read to last 512 KB if initial file is huge
        if (LastSize = 0) and (Delta > 512 * 1024) then
        begin
          FS.Position := Sz - 512 * 1024;
          Delta := 512 * 1024;
        end
        else
          FS.Position := LastSize;
        SetLength(Buf, Integer(Delta));
        var Got := FS.Read(Buf[0], Integer(Delta));
        if Got > 0 then
        begin
          SetLength(Buf, Got);
          Chunk := TEncoding.UTF8.GetString(Buf);
          Memo.SelStart := Length(Memo.Text);
          Memo.SelLength := 0;
          Memo.SelText := Chunk;
          SendMessage(Memo.Handle, EM_SCROLLCARET, 0, 0);
        end;
      end;
      LastSize := Sz;
    finally
      FS.Free;
    end;
  except
  end;
end;

procedure TLogTailController.OnTogglePause(Sender: TObject);
begin
  Paused := not Paused;
  if BtnPause <> nil then
    BtnPause.Caption := IfThen(Paused, 'Resume', 'Pause');
end;

type
  TLauncherController = class
  public
    Ctx: TExecContext;
    CmdEdit: TEdit;
    OutMemo: TMemo;
    procedure RunCmd(const CmdLine: string);
    procedure OnRunClick(Sender: TObject);
    procedure OnCmdKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure OnQuickSysInfo(Sender: TObject);
    procedure OnQuickPs(Sender: TObject);
    procedure OnQuickPorts(Sender: TObject);
    procedure OnQuickProject(Sender: TObject);
    procedure OnQuickBrain(Sender: TObject);
    procedure OnQuickHelp(Sender: TObject);
  end;

procedure TLauncherController.RunCmd(const CmdLine: string);
var
  OldNoColor: Boolean;
  Res: TCommandResult;
begin
  if Trim(CmdLine) = '' then Exit;
  CmdEdit.Text := CmdLine;
  OldNoColor := Ctx.NoColor;
  Ctx.NoColor := True;
  try
    Res := TShellEngine.ExecuteLine(Ctx, CmdLine, False);
    try
      if Res.Success then
        OutMemo.Text := Res.TextOutput
      else
        OutMemo.Text := 'Error: ' + Res.ErrorMessage;
    finally
      Res.FreeData;
    end;
  finally
    Ctx.NoColor := OldNoColor;
  end;
end;

procedure TLauncherController.OnRunClick(Sender: TObject);
begin
  RunCmd(CmdEdit.Text);
end;

procedure TLauncherController.OnCmdKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    Key := 0;
    RunCmd(CmdEdit.Text);
  end;
end;

procedure TLauncherController.OnQuickSysInfo(Sender: TObject); begin RunCmd('sysinfo'); end;
procedure TLauncherController.OnQuickPs(Sender: TObject); begin RunCmd('ps'); end;
procedure TLauncherController.OnQuickPorts(Sender: TObject); begin RunCmd('net ports --listen'); end;
procedure TLauncherController.OnQuickProject(Sender: TObject); begin RunCmd('project .'); end;
procedure TLauncherController.OnQuickBrain(Sender: TObject); begin RunCmd('agent context'); end;
procedure TLauncherController.OnQuickHelp(Sender: TObject); begin RunCmd('help'); end;

type
  TDashboardController = class
  public
    Memo: TMemo;
    procedure RefreshStats(Sender: TObject);
  end;

procedure TDashboardController.RefreshStats(Sender: TObject);
var
  MS: TMemoryStatusEx;
  SI: TSystemInfo;
  UptimeSec: UInt64;
  SB: TStringBuilder;
  DriveBitMask: DWORD;
  I: Integer;
  DriveRoot: string;
  FreeAvail, TotalBytes, TotalFree: Int64;
begin
  GetNativeSystemInfo(SI);
  ZeroMemory(@MS, SizeOf(MS));
  MS.dwLength := SizeOf(MS);
  GlobalMemoryStatusEx(MS);
  UptimeSec := GetTickCount64 div 1000;

  SB := TStringBuilder.Create;
  try
    SB.AppendLine('=== AgentWinCLI Live System Dashboard ===');
    SB.AppendLine('Updated:  ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    SB.AppendLine('OS:       ' + TOSVersion.ToString);
    SB.AppendLine(Format('CPUs:     %d logical processors', [SI.dwNumberOfProcessors]));
    SB.AppendLine(Format('Memory:   %s free / %s total (%d%% used)',
      [FormatBytes(Int64(MS.ullAvailPhys)), FormatBytes(Int64(MS.ullTotalPhys)), MS.dwMemoryLoad]));
    SB.AppendLine(Format('Uptime:   %d hours, %d minutes, %d seconds',
      [UptimeSec div 3600, (UptimeSec mod 3600) div 60, UptimeSec mod 60]));
    SB.AppendLine;
    SB.AppendLine('Fixed Drives:');
    DriveBitMask := GetLogicalDrives;
    for I := 0 to 25 do
      if (DriveBitMask and (1 shl I)) <> 0 then
      begin
        DriveRoot := Char(Ord('A') + I) + ':\';
        if (GetDriveType(PChar(DriveRoot)) = DRIVE_FIXED) and
           GetDiskFreeSpaceEx(PChar(DriveRoot), FreeAvail, TotalBytes, @TotalFree) then
          SB.AppendLine(Format('  %s  %s free / %s total',
            [DriveRoot, FormatBytes(FreeAvail), FormatBytes(TotalBytes)]));
      end;
    Memo.Text := SB.ToString;
  finally
    SB.Free;
  end;
end;

type
  TWinInfo = record
    Hwnd: HWND;
    Pid: DWORD;
    Title: string;
    ClassName: string;
  end;

  PWinEnumCtx = ^TWinEnumCtx;
  TWinEnumCtx = record
    List: TList<TWinInfo>;
    Filter: string;
  end;

function EnumWinProc(Wnd: HWND; LParam: LPARAM): BOOL; stdcall;
var
  Ctx: PWinEnumCtx;
  TitleBuf, ClassBuf: array[0..511] of Char;
  Info: TWinInfo;
begin
  Result := True;
  if not IsWindowVisible(Wnd) then Exit;
  if GetWindowTextLength(Wnd) = 0 then Exit;

  GetWindowText(Wnd, TitleBuf, Length(TitleBuf));
  GetClassName(Wnd, ClassBuf, Length(ClassBuf));
  Info.Title := Trim(string(TitleBuf));
  if Info.Title = '' then Exit;

  Ctx := PWinEnumCtx(LParam);
  if (Ctx.Filter <> '') and (Pos(Ctx.Filter, LowerCase(Info.Title)) = 0) and
     (Pos(Ctx.Filter, LowerCase(string(ClassBuf))) = 0) then
    Exit;

  Info.Hwnd := Wnd;
  Info.ClassName := string(ClassBuf);
  Info.Pid := 0;
  GetWindowThreadProcessId(Wnd, @Info.Pid);
  Ctx.List.Add(Info);
end;

function CmdUi(Ctx: TExecContext; Args: TParsedArgs): TCommandResult;
var
  Sub: string;
  JObj: TJSONObject;
begin
  if Args.Count = 0 then
    Exit(TCommandResult.Fail(
      'Usage: ui <msg|prompt|pick|open|save|folder|view|grid|screenshot|windows|focus> [args...]'));

  Sub := LowerCase(Args.Positional(0));

  if Sub = 'msg' then
  begin
    EnsureVclInit;
    var Text := Args.Positional(1, '');
    if (Text = '') and Ctx.HasStdin then Text := Ctx.StdinText;
    var Title := Args.FlagValue('title', 't', APP_NAME);
    var Kind := LowerCase(Args.FlagValue('type', '', 'info'));

    var Flags: UINT := MB_OK or MB_ICONINFORMATION or MB_TOPMOST;
    if Kind = 'warn' then Flags := MB_OK or MB_ICONWARNING or MB_TOPMOST
    else if Kind = 'error' then Flags := MB_OK or MB_ICONERROR or MB_TOPMOST
    else if Kind = 'question' then Flags := MB_YESNO or MB_ICONQUESTION or MB_TOPMOST;

    var ResCode := MessageBox(0, PChar(Text), PChar(Title), Flags);
    var Btn := 'ok';
    case ResCode of
      IDYES:    Btn := 'yes';
      IDNO:     Btn := 'no';
      IDCANCEL: Btn := 'cancel';
    end;
    JObj := TJSONObject.Create;
    JObj.AddPair('button', Btn);
    Exit(TCommandResult.Ok(Btn, JObj));
  end
  else if Sub = 'prompt' then
  begin
    EnsureVclInit;
    var PromptText := Args.Positional(1, 'Enter value:');
    var Title := Args.FlagValue('title', 't', APP_NAME);
    var Val := Args.FlagValue('default', 'd', '');
    var Accepted := InputQuery(Title, PromptText, Val);
    JObj := TJSONObject.Create;
    JObj.AddPair('accepted', TJSONBool.Create(Accepted));
    JObj.AddPair('value', Val);
    if Accepted then
      Exit(TCommandResult.Ok(Val, JObj))
    else
      Exit(TCommandResult.Fail('User cancelled input dialog', 1, JObj));
  end
  else if Sub = 'pick' then
  begin
    EnsureVclInit;
    var Title := Args.FlagValue('title', 't', 'Select Item');
    var ItemsStr := Args.FlagValue('items', 'i', '');
    var ItemsArr: TArray<string>;
    if ItemsStr <> '' then
      ItemsArr := ItemsStr.Split([','])
    else if Ctx.HasStdin then
      ItemsArr := Ctx.StdinText.Replace(#13#10, #10).Split([#10], TStringSplitOptions.ExcludeEmpty)
    else
      Exit(TCommandResult.Fail('Usage: ui pick --items="A,B,C" [--title="Select"] (or pipe lines via stdin)'));

    var Frm := TForm.CreateNew(nil);
    var Ctrl := TPickerController.Create;
    try
      Frm.Caption := Title;
      Frm.Width := 500;
      Frm.Height := 420;
      Frm.Position := poScreenCenter;
      ApplyModernWindow(Frm, CLR_ACCENT);

      var Search := TEdit.Create(Frm);
      Search.Parent := Frm;
      Search.Align := alTop;
      Search.AlignWithMargins := True;
      Search.BorderStyle := bsNone;
      Search.Color := CLR_INPUT;
      Search.Font.Color := CLR_TEXT;
      Search.Font.Size := 11;
      Search.TextHint := 'Type to filter...';

      var Pnl := TPanel.Create(Frm);
      Pnl.Parent := Frm;
      Pnl.Align := alBottom;
      Pnl.Height := 48;
      Pnl.BevelOuter := bvNone;
      Pnl.ParentBackground := False;
      Pnl.Color := CLR_SURFACE;

      var BtnOk := TModernButton.CreateModern(Frm, Pnl, 'Select', 304, 9, 86, 30, True, mrOk, Frm);
      BtnOk.Anchors := [akRight, akBottom];

      var BtnCancel := TModernButton.CreateModern(Frm, Pnl, 'Cancel', 398, 9, 86, 30, False, mrCancel, Frm);
      BtnCancel.Anchors := [akRight, akBottom];

      var LB := TListBox.Create(Frm);
      LB.Parent := Frm;
      LB.Align := alClient;
      LB.AlignWithMargins := True;
      LB.BorderStyle := bsNone;
      LB.Style := lbOwnerDrawFixed;
      LB.Color := CLR_SURFACE;
      LB.Font.Color := CLR_TEXT;
      LB.ItemHeight := 34;
      SetWindowTheme(LB.Handle, 'DarkMode_Explorer', nil);

      Ctrl.AllItems := ItemsArr;
      Ctrl.SearchEdit := Search;
      Ctrl.ListBox := LB;
      Ctrl.Form := Frm;
      Search.OnChange := Ctrl.OnSearchChange;
      Search.OnKeyDown := Ctrl.OnSearchKeyDown;
      LB.OnDblClick := Ctrl.OnListDblClick;
      LB.OnDrawItem := Ctrl.OnDrawItem;
      Frm.ActiveControl := Search;
      Ctrl.OnSearchChange(nil);

      if (Frm.ShowModal = mrOk) and (LB.ItemIndex >= 0) then
      begin
        var Selected := LB.Items[LB.ItemIndex];
        JObj := TJSONObject.Create;
        JObj.AddPair('selected', Selected);
        Exit(TCommandResult.Ok(Selected, JObj));
      end;
      Exit(TCommandResult.Fail('Selection cancelled'));
    finally
      Frm.Free;
      Ctrl.Free;
    end;
  end
  else if Sub = 'open' then
  begin
    EnsureVclInit;
    var Dlg := TOpenDialog.Create(nil);
    try
      Dlg.Title := Args.FlagValue('title', 't', 'Open File');
      Dlg.Filter := Args.FlagValue('filter', 'f', 'All Files (*.*)|*.*');
      Dlg.InitialDir := Ctx.Cwd;
      if Args.HasFlag('multi', 'm') then
        Dlg.Options := Dlg.Options + [ofAllowMultiSelect];
      if not Dlg.Execute then
        Exit(TCommandResult.Fail('Open dialog cancelled'));

      var JArr := TJSONArray.Create;
      for var F in Dlg.Files do JArr.Add(F);
      Exit(TCommandResult.Ok(Dlg.Files.Text.Trim, JArr));
    finally
      Dlg.Free;
    end;
  end
  else if Sub = 'save' then
  begin
    EnsureVclInit;
    var Dlg := TSaveDialog.Create(nil);
    try
      Dlg.Title := Args.FlagValue('title', 't', 'Save File');
      Dlg.Filter := Args.FlagValue('filter', 'f', 'All Files (*.*)|*.*');
      Dlg.FileName := Args.FlagValue('default', 'd', '');
      Dlg.InitialDir := Ctx.Cwd;
      if not Dlg.Execute then
        Exit(TCommandResult.Fail('Save dialog cancelled'));
      JObj := TJSONObject.Create;
      JObj.AddPair('path', Dlg.FileName);
      Exit(TCommandResult.Ok(Dlg.FileName, JObj));
    finally
      Dlg.Free;
    end;
  end
  else if Sub = 'folder' then
  begin
    EnsureVclInit;
    var Dlg := TFileOpenDialog.Create(nil);
    try
      Dlg.Title := Args.FlagValue('title', 't', 'Select Folder');
      Dlg.Options := [fdoPickFolders, fdoPathMustExist];
      Dlg.DefaultFolder := Ctx.Cwd;
      if not Dlg.Execute then
        Exit(TCommandResult.Fail('Folder dialog cancelled'));
      JObj := TJSONObject.Create;
      JObj.AddPair('path', Dlg.FileName);
      Exit(TCommandResult.Ok(Dlg.FileName, JObj));
    finally
      Dlg.Free;
    end;
  end
  else if Sub = 'view' then
  begin
    EnsureVclInit;
    var Content := '';
    var Title := Args.FlagValue('title', 't', 'AgentWinCLI Viewer');
    if Args.Count >= 2 then
    begin
      var P := Ctx.ResolvePath(Args.Positional(1));
      if not TFile.Exists(P) then Exit(TCommandResult.Fail('File not found: ' + P));
      Content := TFile.ReadAllText(P, TEncoding.UTF8);
      if not Args.HasFlag('title', 't') then Title := ExtractFileName(P);
    end
    else if Ctx.HasStdin then
      Content := Ctx.StdinText
    else
      Exit(TCommandResult.Fail('Usage: ui view [file] [--title="Title"] (or pipe stdin)'));

    var Frm := TForm.CreateNew(nil);
    try
      Frm.Caption := Title;
      Frm.Width := 900;
      Frm.Height := 620;
      Frm.Position := poScreenCenter;
      ApplyModernWindow(Frm, CLR_ACCENT);

      var Memo := TMemo.Create(Frm);
      Memo.Parent := Frm;
      Memo.Align := alClient;
      Memo.BorderStyle := bsNone;
      Memo.ScrollBars := ssBoth;
      Memo.WordWrap := False;
      Memo.ReadOnly := True;
      Memo.Color := CLR_SURFACE;
      Memo.Font.Name := 'Consolas';
      Memo.Font.Size := 10;
      Memo.Font.Color := CLR_TEXT;
      Memo.Text := Content;
      SetWindowTheme(Memo.Handle, 'DarkMode_Explorer', nil);
      AddStatusFooter(Frm, Format('%d chars  |  Esc to close', [Length(Content)]));

      Frm.ShowModal;
      Exit(TCommandResult.Ok('Viewer closed.'));
    finally
      Frm.Free;
    end;
  end
  else if Sub = 'grid' then
  begin
    EnsureVclInit;
    var Content := '';
    var Title := Args.FlagValue('title', 't', 'AgentWinCLI Data Grid');
    if Args.Count >= 2 then
    begin
      var P := Ctx.ResolvePath(Args.Positional(1));
      if not TFile.Exists(P) then Exit(TCommandResult.Fail('File not found: ' + P));
      Content := TFile.ReadAllText(P, TEncoding.UTF8);
      if not Args.HasFlag('title', 't') then Title := ExtractFileName(P);
    end
    else if Ctx.HasStdin then
      Content := Ctx.StdinText
    else
      Exit(TCommandResult.Fail('Usage: ui grid [file.csv] [--title="Title"] (or pipe CSV via stdin)'));

    var Lines := Content.Replace(#13#10, #10).Split([#10], TStringSplitOptions.ExcludeEmpty);
    if Length(Lines) = 0 then
      Exit(TCommandResult.Fail('No rows to display'));

    var Frm := TForm.CreateNew(nil);
    try
      Frm.Caption := Title;
      Frm.Width := 980;
      Frm.Height := 620;
      Frm.Position := poScreenCenter;
      ApplyModernWindow(Frm, CLR_ACCENT);

      var Grid := TStringGrid.Create(Frm);
      Grid.Parent := Frm;
      Grid.Align := alClient;
      Grid.BorderStyle := bsNone;
      Grid.Color := CLR_BG;
      Grid.DefaultDrawing := False;
      Grid.DefaultRowHeight := 30;
      Grid.FixedCols := 0;
      Grid.FixedRows := IfThen(Length(Lines) > 1, 1, 0);
      Grid.Options := Grid.Options + [goColSizing, goRowSelect];
      Grid.RowCount := Length(Lines);
      Grid.OnDrawCell := ModernUx.OnDrawGridCell;
      SetWindowTheme(Grid.Handle, 'DarkMode_Explorer', nil);

      var MaxCols := 1;
      for var R := 0 to High(Lines) do
      begin
        var Cells := Lines[R].Split([',']);
        if Length(Cells) > MaxCols then MaxCols := Length(Cells);
        if Grid.ColCount < MaxCols then Grid.ColCount := MaxCols;
        for var C := 0 to High(Cells) do
          Grid.Cells[C, R] := Cells[C].Trim(['"']);
      end;
      for var C := 0 to Grid.ColCount - 1 do
        Grid.ColWidths[C] := 160;
      AddStatusFooter(Frm, Format('%d row(s)  |  Esc to close', [Length(Lines)]));

      Frm.ShowModal;
      Exit(TCommandResult.Ok(Format('Displayed %d row(s) in VCL Grid.', [Length(Lines)])));
    finally
      Frm.Free;
    end;
  end
  else if Sub = 'screenshot' then
  begin
    var OutPath := Ctx.ResolvePath(Args.FlagValue('out', 'o', 'screenshot.png'));
    var OutDir := ExtractFileDir(OutPath);
    if (OutDir <> '') and not TDirectory.Exists(OutDir) then
      TDirectory.CreateDirectory(OutDir);
    var W := GetSystemMetrics(SM_CXSCREEN);
    var H := GetSystemMetrics(SM_CYSCREEN);
    var ScreenDC: HDC := 0;
    var Bmp: TBitmap := nil;
    var Png: TPngImage := nil;
    try
      ScreenDC := GetDC(0);
      if ScreenDC = 0 then Exit(TCommandResult.Fail('GetDC(0) failed'));
      Bmp := TBitmap.Create;
      Png := TPngImage.Create;
      Bmp.PixelFormat := pf24bit;
      Bmp.SetSize(W, H);
      BitBlt(Bmp.Canvas.Handle, 0, 0, W, H, ScreenDC, 0, 0, SRCCOPY);
      Png.Assign(Bmp);
      Png.SaveToFile(OutPath);
    finally
      if ScreenDC <> 0 then ReleaseDC(0, ScreenDC);
      Png.Free;
      Bmp.Free;
    end;
    JObj := TJSONObject.Create;
    JObj.AddPair('path', OutPath);
    JObj.AddPair('width', TJSONNumber.Create(W));
    JObj.AddPair('height', TJSONNumber.Create(H));
    Exit(TCommandResult.Ok(Format('Saved %dx%d screenshot to %s', [W, H, OutPath]), JObj));
  end
  else if Sub = 'windows' then
  begin
    var EnumCtx: TWinEnumCtx;
    EnumCtx.List := TList<TWinInfo>.Create;
    EnumCtx.Filter := LowerCase(Args.FlagValue('filter', 'f', Args.Positional(1, '')));
    try
      EnumWindows(@EnumWinProc, LPARAM(@EnumCtx));
      var JArr := TJSONArray.Create;
      var Rows: TArray<TArray<string>>;
      SetLength(Rows, EnumCtx.List.Count);
      for var I := 0 to EnumCtx.List.Count - 1 do
      begin
        var W := EnumCtx.List[I];
        var JItem := TJSONObject.Create;
        JItem.AddPair('hwnd', TJSONNumber.Create(Int64(W.Hwnd)));
        JItem.AddPair('pid', TJSONNumber.Create(W.Pid));
        JItem.AddPair('class', W.ClassName);
        JItem.AddPair('title', W.Title);
        JArr.AddElement(JItem);
        Rows[I] := [IntToStr(Int64(W.Hwnd)), IntToStr(W.Pid), W.ClassName, W.Title];
      end;
      Exit(TCommandResult.Ok(
        TConsoleHelper.RenderTable(['HWND', 'PID', 'CLASS', 'TITLE'], Rows, Ctx.NoColor), JArr));
    finally
      EnumCtx.List.Free;
    end;
  end
  else if Sub = 'focus' then
  begin
    var Target := Args.Positional(1, '');
    if Target = '' then Exit(TCommandResult.Fail('Usage: ui focus <hwnd|title-substring>'));

    var TargetHwnd: HWND := 0;
    var NumHwnd: Int64;
    if TryStrToInt64(Target, NumHwnd) then
      TargetHwnd := HWND(NumHwnd)
    else
    begin
      var EnumCtx: TWinEnumCtx;
      EnumCtx.List := TList<TWinInfo>.Create;
      EnumCtx.Filter := LowerCase(Target);
      try
        EnumWindows(@EnumWinProc, LPARAM(@EnumCtx));
        if EnumCtx.List.Count > 0 then
          TargetHwnd := EnumCtx.List[0].Hwnd;
      finally
        EnumCtx.List.Free;
      end;
    end;

    if (TargetHwnd = 0) or not IsWindow(TargetHwnd) then
      Exit(TCommandResult.Fail('Window not found: ' + Target));

    ShowWindow(TargetHwnd, SW_RESTORE);
    SetForegroundWindow(TargetHwnd);
    Exit(TCommandResult.Ok(Format('Focused window HWND %d', [Int64(TargetHwnd)])));
  end
  else if Sub = 'confirm' then
  begin
    EnsureVclInit;
    var Question := Args.Positional(1, 'Are you sure?');
    var Title := Args.FlagValue('title', 't', APP_NAME);
    var ResCode := MessageBox(0, PChar(Question), PChar(Title),
      MB_YESNO or MB_ICONQUESTION or MB_TOPMOST);
    var Yes := (ResCode = IDYES);
    JObj := TJSONObject.Create;
    JObj.AddPair('confirmed', TJSONBool.Create(Yes));
    if Yes then Exit(TCommandResult.Ok('yes', JObj))
    else Exit(TCommandResult.Fail('no', 1, JObj));
  end
  else if Sub = 'color' then
  begin
    EnsureVclInit;
    var Dlg := TColorDialog.Create(nil);
    try
      Dlg.Options := [cdFullOpen];
      if not Dlg.Execute then
        Exit(TCommandResult.Fail('Color dialog cancelled'));
      var RGBVal := ColorToRGB(Dlg.Color);
      var R := GetRValue(RGBVal);
      var G := GetGValue(RGBVal);
      var B := GetBValue(RGBVal);
      var Hex := Format('#%.2X%.2X%.2X', [R, G, B]);
      JObj := TJSONObject.Create;
      JObj.AddPair('hex', Hex);
      JObj.AddPair('r', TJSONNumber.Create(R));
      JObj.AddPair('g', TJSONNumber.Create(G));
      JObj.AddPair('b', TJSONNumber.Create(B));
      Exit(TCommandResult.Ok(Hex, JObj));
    finally
      Dlg.Free;
    end;
  end
  else if Sub = 'multi' then
  begin
    EnsureVclInit;
    var Title := Args.FlagValue('title', 't', 'Select Items');
    var ItemsStr := Args.FlagValue('items', 'i', '');
    var ItemsArr: TArray<string>;
    if ItemsStr <> '' then
      ItemsArr := ItemsStr.Split([','])
    else if Ctx.HasStdin then
      ItemsArr := Ctx.StdinText.Replace(#13#10, #10).Split([#10], TStringSplitOptions.ExcludeEmpty)
    else
      Exit(TCommandResult.Fail('Usage: ui multi --items="A,B,C" [--title="Select"]'));

    var Frm := TForm.CreateNew(nil);
    try
      Frm.Caption := Title;
      Frm.Width := 480; Frm.Height := 400;
      Frm.Position := poScreenCenter;
      ApplyModernWindow(Frm, CLR_ACCENT);

      var Pnl := TPanel.Create(Frm);
      Pnl.Parent := Frm; Pnl.Align := alBottom; Pnl.Height := 48; Pnl.BevelOuter := bvNone;
      Pnl.ParentBackground := False; Pnl.Color := CLR_SURFACE;

      var BtnOk := TModernButton.CreateModern(Frm, Pnl, 'Confirm', 284, 9, 86, 30, True, mrOk, Frm);
      BtnOk.Anchors := [akRight, akBottom];

      var BtnCancel := TModernButton.CreateModern(Frm, Pnl, 'Cancel', 378, 9, 86, 30, False, mrCancel, Frm);
      BtnCancel.Anchors := [akRight, akBottom];

      var CLB := TCheckListBox.Create(Frm);
      CLB.Parent := Frm; CLB.Align := alClient; CLB.AlignWithMargins := True;
      CLB.BorderStyle := bsNone; CLB.Color := CLR_SURFACE; CLB.Font.Color := CLR_TEXT; CLB.ItemHeight := 26;
      for var S in ItemsArr do CLB.Items.Add(Trim(S));

      if Frm.ShowModal <> mrOk then
        Exit(TCommandResult.Fail('Selection cancelled'));

      var JArr := TJSONArray.Create;
      var SB := TStringBuilder.Create;
      try
        for var I := 0 to CLB.Count - 1 do
          if CLB.Checked[I] then
          begin
            JArr.Add(CLB.Items[I]);
            SB.AppendLine(CLB.Items[I]);
          end;
        Exit(TCommandResult.Ok(TrimRight(SB.ToString), JArr));
      finally
        SB.Free;
      end;
    finally
      Frm.Free;
    end;
  end
  else if Sub = 'form' then
  begin
    EnsureVclInit;
    // Declarative form: --fields="name:text:Aymen,port:number:8080,env:choice:dev|prod,tls:check:true,pass:password:"
    var FieldsSpec := Args.FlagValue('fields', 'f', '');
    if FieldsSpec = '' then
      Exit(TCommandResult.Fail('Usage: ui form --title="Config" --fields="name:text:default,env:choice:dev|prod,tls:check:true"'));

    var FieldDefs := FieldsSpec.Split([',']);
    var Frm := TForm.CreateNew(nil);
    var ControlsMap := TDictionary<string, TControl>.Create;
    var FieldTypes := TDictionary<string, string>.Create;
    var FieldOrder := TList<string>.Create;
    try
      Frm.Caption := Args.FlagValue('title', 't', 'AgentWinCLI Form');
      Frm.Width := 520;
      Frm.Height := Min(700, 140 + Length(FieldDefs) * 46);
      Frm.Position := poScreenCenter;
      Frm.Tag := 1; // Enter submits form
      ApplyModernWindow(Frm, CLR_ACCENT);

      var Y := 16;
      for var Def in FieldDefs do
      begin
        var Parts := Def.Split([':'], 3);
        if Length(Parts) < 1 then Continue;
        var FName := Trim(Parts[0]);
        var FType := 'text';
        var FDefVal := '';
        if Length(Parts) >= 2 then FType := LowerCase(Trim(Parts[1]));
        if Length(Parts) >= 3 then FDefVal := Parts[2];

        FieldOrder.Add(FName);
        FieldTypes.AddOrSetValue(FName, FType);

        if FType = 'check' then
        begin
          var CB := TCheckBox.Create(Frm);
          CB.Parent := Frm;
          CB.Caption := FName;
          CB.Color := CLR_BG;
          CB.Font.Color := CLR_TEXT;
          CB.Checked := SameText(FDefVal, 'true') or (FDefVal = '1');
          CB.SetBounds(130, Y, 330, 24);
          SetWindowTheme(CB.Handle, 'DarkMode_Explorer', nil);
          ControlsMap.AddOrSetValue(FName, CB);
        end
        else
        begin
          var Lbl := TLabel.Create(Frm);
          Lbl.Parent := Frm;
          Lbl.Caption := FName + ':';
          Lbl.Font.Color := CLR_MUTED;
          Lbl.SetBounds(18, Y + 5, 108, 22);

          if FType = 'choice' then
          begin
            var Cmb := TComboBox.Create(Frm);
            Cmb.Parent := Frm;
            Cmb.Style := csDropDownList;
            Cmb.Color := CLR_INPUT;
            Cmb.Font.Color := CLR_TEXT;
            Cmb.SetBounds(130, Y, 330, 28);
            SetWindowTheme(Cmb.Handle, 'DarkMode_CFD', nil);
            for var Opt in FDefVal.Split(['|']) do Cmb.Items.Add(Opt);
            if Cmb.Items.Count > 0 then Cmb.ItemIndex := 0;
            ControlsMap.AddOrSetValue(FName, Cmb);
          end
          else
          begin
            var Box := TPanel.Create(Frm);
            Box.Parent := Frm;
            Box.BevelOuter := bvNone;
            Box.ParentBackground := False;
            Box.Color := CLR_BORDER;
            Box.SetBounds(130, Y, 330, 30);

            var Inner := TPanel.Create(Frm);
            Inner.Parent := Box;
            Inner.BevelOuter := bvNone;
            Inner.ParentBackground := False;
            Inner.Color := CLR_INPUT;
            Inner.SetBounds(1, 1, 328, 28);

            var Ed := TEdit.Create(Frm);
            Ed.Parent := Inner;
            Ed.BorderStyle := bsNone;
            Ed.Color := CLR_INPUT;
            Ed.Font.Color := CLR_TEXT;
            Ed.Text := FDefVal;
            if FType = 'password' then Ed.PasswordChar := '*';
            Ed.SetBounds(8, 5, 312, 20);
            Ed.OnEnter := ModernUx.OnInputEnter;
            Ed.OnExit := ModernUx.OnInputExit;
            if Frm.ActiveControl = nil then Frm.ActiveControl := Ed;
            ControlsMap.AddOrSetValue(FName, Ed);
          end;
        end;
        Inc(Y, 40);
      end;

      var Pnl := TPanel.Create(Frm);
      Pnl.Parent := Frm; Pnl.Align := alBottom; Pnl.Height := 50; Pnl.BevelOuter := bvNone;
      Pnl.ParentBackground := False; Pnl.Color := CLR_SURFACE;

      var BtnOk := TModernButton.CreateModern(Frm, Pnl, 'Submit', 300, 10, 86, 30, True, mrOk, Frm);
      BtnOk.Anchors := [akRight, akBottom];

      var BtnCancel := TModernButton.CreateModern(Frm, Pnl, 'Cancel', 394, 10, 86, 30, False, mrCancel, Frm);
      BtnCancel.Anchors := [akRight, akBottom];

      if Frm.ShowModal <> mrOk then
        Exit(TCommandResult.Fail('Form cancelled'));

      JObj := TJSONObject.Create;
      var SB := TStringBuilder.Create;
      try
        for var FName in FieldOrder do
        begin
          var Ctrl := ControlsMap[FName];
          var FType := FieldTypes[FName];
          if Ctrl is TCheckBox then
          begin
            JObj.AddPair(FName, TJSONBool.Create(TCheckBox(Ctrl).Checked));
            SB.AppendLine(FName + '=' + BoolToStr(TCheckBox(Ctrl).Checked, True));
          end
          else if Ctrl is TComboBox then
          begin
            JObj.AddPair(FName, TComboBox(Ctrl).Text);
            SB.AppendLine(FName + '=' + TComboBox(Ctrl).Text);
          end
          else if Ctrl is TEdit then
          begin
            if FType = 'number' then
              JObj.AddPair(FName, TJSONNumber.Create(StrToFloatDef(TEdit(Ctrl).Text, 0)))
            else
              JObj.AddPair(FName, TEdit(Ctrl).Text);
            SB.AppendLine(FName + '=' + TEdit(Ctrl).Text);
          end;
        end;
        Exit(TCommandResult.Ok(TrimRight(SB.ToString), JObj));
      finally
        SB.Free;
      end;
    finally
      FieldOrder.Free;
      FieldTypes.Free;
      ControlsMap.Free;
      Frm.Free;
    end;
  end
  else if Sub = 'diff' then
  begin
    EnsureVclInit;
    if Args.Count < 3 then
      Exit(TCommandResult.Fail('Usage: ui diff <fileA> <fileB>'));
    var FileA := Ctx.ResolvePath(Args.Positional(1));
    var FileB := Ctx.ResolvePath(Args.Positional(2));
    if not TFile.Exists(FileA) then Exit(TCommandResult.Fail('File not found: ' + FileA));
    if not TFile.Exists(FileB) then Exit(TCommandResult.Fail('File not found: ' + FileB));

    var Frm := TForm.CreateNew(nil);
    try
      Frm.Caption := Format('Diff: %s  vs  %s', [ExtractFileName(FileA), ExtractFileName(FileB)]);
      Frm.Width := 1120; Frm.Height := 660;
      Frm.Position := poScreenCenter;
      ApplyModernWindow(Frm, CLR_ACCENT);

      var LeftMemo := TMemo.Create(Frm);
      LeftMemo.Parent := Frm; LeftMemo.Align := alLeft; LeftMemo.Width := 550; LeftMemo.BorderStyle := bsNone;
      LeftMemo.ScrollBars := ssBoth; LeftMemo.WordWrap := False; LeftMemo.ReadOnly := True;
      LeftMemo.Color := CLR_SURFACE; LeftMemo.Font.Name := 'Consolas'; LeftMemo.Font.Size := 10; LeftMemo.Font.Color := CLR_TEXT;
      LeftMemo.Text := TFile.ReadAllText(FileA, TEncoding.UTF8);

      var Split := TSplitter.Create(Frm);
      Split.Parent := Frm; Split.Align := alLeft; Split.Width := 4; Split.Color := CLR_BORDER;

      var RightMemo := TMemo.Create(Frm);
      RightMemo.Parent := Frm; RightMemo.Align := alClient; RightMemo.BorderStyle := bsNone;
      RightMemo.ScrollBars := ssBoth; RightMemo.WordWrap := False; RightMemo.ReadOnly := True;
      RightMemo.Color := CLR_SURFACE; RightMemo.Font.Name := 'Consolas'; RightMemo.Font.Size := 10; RightMemo.Font.Color := CLR_TEXT;
      RightMemo.Text := TFile.ReadAllText(FileB, TEncoding.UTF8);

      Frm.ShowModal;
      Exit(TCommandResult.Ok('Diff viewer closed.'));
    finally
      Frm.Free;
    end;
  end
  else if Sub = 'toast' then
  begin
    EnsureVclInit;
    var Title := Args.Positional(1, APP_NAME);
    var Msg := Args.Positional(2, '');
    if Msg = '' then begin Msg := Title; Title := APP_NAME; end;
    var Duration := Max(800, Args.FlagInt('duration', 'd', 3500));
    var Kind := LowerCase(Args.FlagValue('type', '', 'info'));
    var PosName := LowerCase(Args.FlagValue('position', 'p', 'bottom-right'));
    var Accent := SemanticAccent(Kind);

    var Glyph: string := 'i';
    if (Kind = 'success') or (Kind = 'ok') then Glyph := 'OK'
    else if (Kind = 'warn') or (Kind = 'warning') then Glyph := '!'
    else if (Kind = 'error') or (Kind = 'fail') then Glyph := 'X';

    var WorkArea: TRect;
    SystemParametersInfo(SPI_GETWORKAREA, 0, @WorkArea, 0);

    var Frm := TForm.CreateNew(nil);
    var Ctrl := TToastController.Create;
    try
      Ctrl.Form := Frm;
      Ctrl.DurationMs := Cardinal(Duration);
      Ctrl.StartTick := GetTickCount64;
      Ctrl.Closing := False;

      Frm.BorderStyle := bsNone;
      Frm.FormStyle := fsStayOnTop;
      Frm.AlphaBlend := True;
      Frm.AlphaBlendValue := 16;
      Frm.Width := 380; Frm.Height := 104;
      ApplyModernWindow(Frm, Accent);

      if PosName = 'top-right' then
      begin Frm.Left := WorkArea.Right - Frm.Width - 18; Frm.Top := WorkArea.Top + 18; end
      else if PosName = 'top-left' then
      begin Frm.Left := WorkArea.Left + 18; Frm.Top := WorkArea.Top + 18; end
      else if PosName = 'bottom-left' then
      begin Frm.Left := WorkArea.Left + 18; Frm.Top := WorkArea.Bottom - Frm.Height - 18; end
      else
      begin Frm.Left := WorkArea.Right - Frm.Width - 18; Frm.Top := WorkArea.Bottom - Frm.Height - 18; end;

      Frm.OnClick := Ctrl.OnClickClose;

      // Left glowing accent strip
      var AccentBar := TPanel.Create(Frm);
      AccentBar.Parent := Frm; AccentBar.BevelOuter := bvNone; AccentBar.ParentBackground := False;
      AccentBar.Color := Accent; AccentBar.SetBounds(0, 0, 5, Frm.Height);
      AccentBar.OnClick := Ctrl.OnClickClose;

      // Semantic badge
      var Badge := TPanel.Create(Frm);
      Badge.Parent := Frm; Badge.BevelOuter := bvNone; Badge.ParentBackground := False;
      Badge.Color := Accent; Badge.SetBounds(18, 22, 32, 32);
      Badge.Caption := Glyph; Badge.Font.Name := 'Segoe UI'; Badge.Font.Size := 9;
      Badge.Font.Style := [fsBold]; Badge.Font.Color := CLR_BG;
      Badge.OnClick := Ctrl.OnClickClose;

      // Title
      var LblT := TLabel.Create(Frm);
      LblT.Parent := Frm; LblT.Caption := Title;
      LblT.Font.Name := 'Segoe UI'; LblT.Font.Size := 11; LblT.Font.Style := [fsBold];
      LblT.Font.Color := CLR_TEXT; LblT.SetBounds(62, 14, 286, 22);
      LblT.OnClick := Ctrl.OnClickClose;

      // Close hint "×"
      var LblX := TLabel.Create(Frm);
      LblX.Parent := Frm; LblX.Caption := 'x';
      LblX.Font.Name := 'Segoe UI'; LblX.Font.Size := 10; LblX.Font.Color := CLR_MUTED;
      LblX.Cursor := crHandPoint; LblX.SetBounds(354, 10, 16, 20);
      LblX.OnClick := Ctrl.OnClickClose;

      // Body message
      var LblM := TLabel.Create(Frm);
      LblM.Parent := Frm; LblM.Caption := Msg; LblM.WordWrap := True;
      LblM.Font.Name := 'Segoe UI'; LblM.Font.Size := 9; LblM.Font.Color := CLR_MUTED;
      LblM.SetBounds(62, 40, 302, 48);
      LblM.OnClick := Ctrl.OnClickClose;

      // Live shrinking countdown bar at bottom
      var Prog := TPanel.Create(Frm);
      Prog.Parent := Frm; Prog.BevelOuter := bvNone; Prog.ParentBackground := False;
      Prog.Color := Accent; Prog.SetBounds(0, Frm.Height - 4, Frm.Width, 4);
      Ctrl.ProgressBar := Prog;

      var Tmr := TTimer.Create(Frm);
      Tmr.Interval := 30;
      Tmr.OnTimer := Ctrl.OnAnimTick;
      Tmr.Enabled := True;

      Frm.ShowModal;
      Exit(TCommandResult.Ok('Toast displayed.'));
    finally
      Frm.Free;
      Ctrl.Free;
    end;
  end
  else if Sub = 'dashboard' then
  begin
    EnsureVclInit;
    var Frm := TForm.CreateNew(nil);
    var Ctrl := TDashboardController.Create;
    try
      Frm.Caption := Args.FlagValue('title', 't', 'AgentWinCLI Live System Dashboard');
      Frm.Width := 680; Frm.Height := 420;
      Frm.Position := poScreenCenter;

      var Memo := TMemo.Create(Frm);
      Memo.Parent := Frm; Memo.Align := alClient; Memo.ReadOnly := True;
      Memo.Font.Name := 'Consolas'; Memo.Font.Size := 10;
      Memo.Color := RGB(24, 28, 36); Memo.Font.Color := RGB(220, 230, 240);
      Ctrl.Memo := Memo;

      var Pnl := TPanel.Create(Frm);
      Pnl.Parent := Frm; Pnl.Align := alBottom; Pnl.Height := 42; Pnl.BevelOuter := bvNone;
      var BtnRef := TButton.Create(Frm);
      BtnRef.Parent := Pnl; BtnRef.Caption := 'Refresh Now';
      BtnRef.SetBounds(12, 7, 110, 28);
      BtnRef.OnClick := Ctrl.RefreshStats;

      var Tmr := TTimer.Create(Frm);
      Tmr.Interval := 2000;
      Tmr.OnTimer := Ctrl.RefreshStats;
      Tmr.Enabled := True;

      Ctrl.RefreshStats(nil);
      Frm.ShowModal;
      Exit(TCommandResult.Ok('Dashboard closed.'));
    finally
      Frm.Free;
      Ctrl.Free;
    end;
  end
  else if Sub = 'window' then
  begin
    if Args.Count < 3 then
      Exit(TCommandResult.Fail('Usage: ui window <move|resize|minimize|maximize|restore|close> <hwnd|title> [--x=0 --y=0 --w=800 --h=600]'));
    var WinAct := LowerCase(Args.Positional(1));
    var Target := Args.Positional(2);

    var TargetHwnd: HWND := 0;
    var NumHwnd: Int64;
    if TryStrToInt64(Target, NumHwnd) then
      TargetHwnd := HWND(NumHwnd)
    else
    begin
      var EnumCtx: TWinEnumCtx;
      EnumCtx.List := TList<TWinInfo>.Create;
      EnumCtx.Filter := LowerCase(Target);
      try
        EnumWindows(@EnumWinProc, LPARAM(@EnumCtx));
        if EnumCtx.List.Count > 0 then TargetHwnd := EnumCtx.List[0].Hwnd;
      finally
        EnumCtx.List.Free;
      end;
    end;

    if (TargetHwnd = 0) or not IsWindow(TargetHwnd) then
      Exit(TCommandResult.Fail('Window not found: ' + Target));

    if WinAct = 'minimize' then ShowWindow(TargetHwnd, SW_MINIMIZE)
    else if WinAct = 'maximize' then ShowWindow(TargetHwnd, SW_MAXIMIZE)
    else if WinAct = 'restore' then ShowWindow(TargetHwnd, SW_RESTORE)
    else if WinAct = 'close' then PostMessage(TargetHwnd, WM_CLOSE, 0, 0)
    else if (WinAct = 'move') or (WinAct = 'resize') then
    begin
      var R: TRect;
      GetWindowRect(TargetHwnd, R);
      var X := Args.FlagInt('x', '', R.Left);
      var Y := Args.FlagInt('y', '', R.Top);
      var W := Args.FlagInt('w', '', R.Width);
      var H := Args.FlagInt('h', '', R.Height);
      MoveWindow(TargetHwnd, X, Y, W, H, True);
    end
    else
      Exit(TCommandResult.Fail('Unknown window action: ' + WinAct));

    Exit(TCommandResult.Ok(Format('Window %d: %s OK', [Int64(TargetHwnd), WinAct])));
  end
  else if Sub = 'about' then
  begin
    EnsureVclInit;
    var Frm := TForm.CreateNew(nil);
    try
      Frm.Caption := 'About ' + APP_NAME;
      Frm.BorderStyle := bsDialog;
      Frm.Position := poScreenCenter;
      Frm.Width := 480; Frm.Height := 270;
      ApplyModernWindow(Frm, CLR_ACCENT);

      var L1 := TLabel.Create(Frm);
      L1.Parent := Frm;
      L1.Caption := Format('%s v%s', [APP_NAME, APP_VERSION]);
      L1.Font.Name := 'Segoe UI'; L1.Font.Size := 16; L1.Font.Style := [fsBold];
      L1.Font.Color := CLR_ACCENT;
      L1.SetBounds(24, 22, 430, 32);

      var L2 := TLabel.Create(Frm);
      L2.Parent := Frm;
      L2.Caption := 'Universal Windows Shell, Scripting, FireDAC DB & AI Agent Platform';
      L2.WordWrap := True;
      L2.Font.Name := 'Segoe UI'; L2.Font.Size := 10; L2.Font.Color := CLR_TEXT;
      L2.SetBounds(24, 62, 430, 38);

      var L3 := TLabel.Create(Frm);
      L3.Parent := Frm;
      L3.Caption := Format('Developer: %s' + sLineBreak + 'Company:   %s' + sLineBreak + 'Commands:  %d registered',
        [APP_AUTHOR, APP_COMPANY, Length(TCommandRegistry.Instance.AllCommands)]);
      L3.Font.Name := 'Consolas'; L3.Font.Size := 10; L3.Font.Color := CLR_MUTED;
      L3.SetBounds(24, 108, 430, 66);

      TModernButton.CreateModern(Frm, Frm, 'Close', 362, 192, 90, 32, True, mrOk, Frm);

      Frm.ShowModal;
      Exit(TCommandResult.Ok(Format('%s v%s by %s (%s)', [APP_NAME, APP_VERSION, APP_AUTHOR, APP_COMPANY])));
    finally
      Frm.Free;
    end;
  end
  else if Sub = 'edit' then
  begin
    EnsureVclInit;
    var FilePath := '';
    var InitialText := '';
    if Args.Count >= 2 then
    begin
      FilePath := Ctx.ResolvePath(Args.Positional(1));
      if TFile.Exists(FilePath) then
        InitialText := TFile.ReadAllText(FilePath, TEncoding.UTF8);
    end
    else if Ctx.HasStdin then
      InitialText := Ctx.StdinText;

    var OutPath := Args.FlagValue('out', 'o', FilePath);
    var Title := Args.FlagValue('title', 't',
      IfThen(FilePath <> '', 'Edit: ' + ExtractFileName(FilePath), 'AgentWinCLI Editor'));

    var Frm := TForm.CreateNew(nil);
    try
      Frm.Caption := Title;
      Frm.Width := 920; Frm.Height := 640;
      Frm.Position := poScreenCenter;
      ApplyModernWindow(Frm, CLR_ACCENT);
      Frm.OnKeyDown := ModernUx.OnEditorKeyDown;

      var Pnl := TPanel.Create(Frm);
      Pnl.Parent := Frm; Pnl.Align := alBottom; Pnl.Height := 48; Pnl.BevelOuter := bvNone;
      Pnl.ParentBackground := False; Pnl.Color := CLR_SURFACE;

      var BtnSave := TModernButton.CreateModern(Frm, Pnl, 'Save (Ctrl+S)', 694, 9, 116, 30, True, mrOk, Frm);
      BtnSave.Anchors := [akRight, akBottom];

      var BtnCancel := TModernButton.CreateModern(Frm, Pnl, 'Cancel', 818, 9, 86, 30, False, mrCancel, Frm);
      BtnCancel.Anchors := [akRight, akBottom];

      var Memo := TMemo.Create(Frm);
      Memo.Parent := Frm; Memo.Align := alClient; Memo.BorderStyle := bsNone;
      Memo.ScrollBars := ssBoth; Memo.WordWrap := False;
      Memo.Color := CLR_SURFACE; Memo.Font.Name := 'Consolas'; Memo.Font.Size := 10; Memo.Font.Color := CLR_TEXT;
      Memo.Text := InitialText;
      SetWindowTheme(Memo.Handle, 'DarkMode_Explorer', nil);

      if Frm.ShowModal <> mrOk then
        Exit(TCommandResult.Fail('Editor cancelled'));

      var FinalText := Memo.Text;
      if OutPath <> '' then
      begin
        var FullOut := Ctx.ResolvePath(OutPath);
        TFile.WriteAllText(FullOut, FinalText, TEncoding.UTF8);
        JObj := TJSONObject.Create;
        JObj.AddPair('saved', TJSONBool.Create(True));
        JObj.AddPair('path', FullOut);
        JObj.AddPair('bytes', TJSONNumber.Create(Length(TEncoding.UTF8.GetBytes(FinalText))));
        Exit(TCommandResult.Ok('Saved to ' + FullOut, JObj));
      end;

      JObj := TJSONObject.Create;
      JObj.AddPair('saved', TJSONBool.Create(True));
      JObj.AddPair('content', FinalText);
      Exit(TCommandResult.Ok(FinalText, JObj));
    finally
      Frm.Free;
    end;
  end
  else if Sub = 'json' then
  begin
    EnsureVclInit;
    var Raw := '';
    var Title := Args.FlagValue('title', 't', 'AgentWinCLI JSON Inspector');
    if Args.Count >= 2 then
    begin
      var P := Ctx.ResolvePath(Args.Positional(1));
      if not TFile.Exists(P) then Exit(TCommandResult.Fail('File not found: ' + P));
      Raw := TFile.ReadAllText(P, TEncoding.UTF8);
      if not Args.HasFlag('title', 't') then Title := 'JSON: ' + ExtractFileName(P);
    end
    else if Ctx.HasStdin then
      Raw := Ctx.StdinText
    else
      Exit(TCommandResult.Fail('Usage: ui json [file.json] [--title="Title"] (or pipe JSON via stdin)'));

    var JVal := TJSONObject.ParseJSONValue(Raw);
    if JVal = nil then Exit(TCommandResult.Fail('Invalid JSON input'));
    var Frm := TForm.CreateNew(nil);
    try
      Frm.Caption := Title;
      Frm.Width := 760; Frm.Height := 580;
      Frm.Position := poScreenCenter;
      ApplyModernWindow(Frm, CLR_ACCENT);

      var TV := TTreeView.Create(Frm);
      TV.Parent := Frm; TV.Align := alClient; TV.ReadOnly := True; TV.BorderStyle := bsNone;
      TV.Color := CLR_SURFACE; TV.Font.Name := 'Consolas'; TV.Font.Size := 10; TV.Font.Color := CLR_TEXT;

      var PopulateNode: TProc<TTreeNode, string, TJSONValue>;
      PopulateNode := procedure(ParentNode: TTreeNode; KeyName: string; V: TJSONValue)
      var
        Node: TTreeNode;
      begin
        if V is TJSONObject then
        begin
          Node := TV.Items.AddChild(ParentNode, KeyName + ' {}');
          for var Pair in TJSONObject(V) do
            PopulateNode(Node, Pair.JsonString.Value, Pair.JsonValue);
        end
        else if V is TJSONArray then
        begin
          Node := TV.Items.AddChild(ParentNode, Format('%s [%d]', [KeyName, TJSONArray(V).Count]));
          for var Idx := 0 to TJSONArray(V).Count - 1 do
            PopulateNode(Node, '[' + IntToStr(Idx) + ']', TJSONArray(V).Items[Idx]);
        end
        else
          TV.Items.AddChild(ParentNode, KeyName + ': ' + V.ToJSON);
      end;

      TV.Items.BeginUpdate;
      try
        PopulateNode(nil, 'root', JVal);
        if TV.Items.Count > 0 then TV.Items[0].Expand(False);
      finally
        PopulateNode := nil; // Break recursive anonymous-method capture cycle
        TV.Items.EndUpdate;
      end;

      Frm.ShowModal;
      Exit(TCommandResult.Ok('JSON inspector closed.'));
    finally
      Frm.Free;
      JVal.Free;
    end;
  end
  else if Sub = 'progress' then
  begin
    EnsureVclInit;
    var Title := Args.FlagValue('title', 't', APP_NAME);
    var Msg := Args.FlagValue('text', '', Args.Positional(1, 'Working...'));
    var Pct := EnsureRange(Args.FlagInt('percent', 'p', 50), 0, 100);
    var Duration := Max(300, Args.FlagInt('duration', 'd', 2000));
    var Marquee := Args.HasFlag('marquee');

    var Frm := TForm.CreateNew(nil);
    var Ctrl := TToastController.Create;
    try
      Ctrl.Form := Frm;
      Frm.Caption := Title;
      Frm.BorderStyle := bsDialog;
      Frm.Position := poScreenCenter;
      Frm.Width := 440; Frm.Height := 148;
      ApplyModernWindow(Frm, CLR_ACCENT);

      var Lbl := TLabel.Create(Frm);
      Lbl.Parent := Frm; Lbl.Caption := Msg;
      Lbl.Font.Name := 'Segoe UI'; Lbl.Font.Size := 10; Lbl.Font.Color := CLR_TEXT;
      Lbl.SetBounds(18, 18, 396, 24);

      var PB := TProgressBar.Create(Frm);
      PB.Parent := Frm; PB.SetBounds(18, 52, 380, 24);
      if Marquee then
        PB.Style := pbstMarquee
      else
      begin
        PB.Min := 0; PB.Max := 100; PB.Position := Pct;
      end;

      var Tmr := TTimer.Create(Frm);
      Tmr.Interval := Duration;
      Tmr.OnTimer := Ctrl.OnTimerTick;
      Tmr.Enabled := True;

      Frm.ShowModal;
      Exit(TCommandResult.Ok('Progress closed.'));
    finally
      Frm.Free;
      Ctrl.Free;
    end;
  end
  else if Sub = 'font' then
  begin
    EnsureVclInit;
    var Dlg := TFontDialog.Create(nil);
    try
      if not Dlg.Execute then
        Exit(TCommandResult.Fail('Font dialog cancelled'));
      var RGBVal := ColorToRGB(Dlg.Font.Color);
      var Hex := Format('#%.2X%.2X%.2X', [GetRValue(RGBVal), GetGValue(RGBVal), GetBValue(RGBVal)]);
      JObj := TJSONObject.Create;
      JObj.AddPair('name', Dlg.Font.Name);
      JObj.AddPair('size', TJSONNumber.Create(Dlg.Font.Size));
      JObj.AddPair('bold', TJSONBool.Create(fsBold in Dlg.Font.Style));
      JObj.AddPair('italic', TJSONBool.Create(fsItalic in Dlg.Font.Style));
      JObj.AddPair('color', Hex);
      Exit(TCommandResult.Ok(Format('%s %dpt (%s)', [Dlg.Font.Name, Dlg.Font.Size, Hex]), JObj));
    finally
      Dlg.Free;
    end;
  end
  else if (Sub = 'monitors') or (Sub = 'screen') then
  begin
    EnsureVclInit;
    var JArr := TJSONArray.Create;
    var Rows: TArray<TArray<string>>;
    SetLength(Rows, Screen.MonitorCount);
    for var I := 0 to Screen.MonitorCount - 1 do
    begin
      var M := Screen.Monitors[I];
      var JItem := TJSONObject.Create;
      JItem.AddPair('index', TJSONNumber.Create(I));
      JItem.AddPair('primary', TJSONBool.Create(M.Primary));
      JItem.AddPair('left', TJSONNumber.Create(M.Left));
      JItem.AddPair('top', TJSONNumber.Create(M.Top));
      JItem.AddPair('width', TJSONNumber.Create(M.Width));
      JItem.AddPair('height', TJSONNumber.Create(M.Height));
      JArr.AddElement(JItem);
      Rows[I] := [IntToStr(I), IfThen(M.Primary, 'PRIMARY', ''),
        Format('%dx%d', [M.Width, M.Height]), Format('(%d,%d)', [M.Left, M.Top])];
    end;
    Exit(TCommandResult.Ok(
      TConsoleHelper.RenderTable(['IDX', 'ROLE', 'RESOLUTION', 'ORIGIN'], Rows, Ctx.NoColor), JArr));
  end
  else if Sub = 'palette' then
  begin
    EnsureVclInit;
    var ItemsStr := Args.FlagValue('items', 'i', '');
    var ItemsArr: TArray<string>;
    if ItemsStr <> '' then
      ItemsArr := ItemsStr.Split([','])
    else
    begin
      var AllCmds := TCommandRegistry.Instance.AllCommands;
      SetLength(ItemsArr, Length(AllCmds));
      for var I := 0 to High(AllCmds) do
        ItemsArr[I] := Format('%-12s  —  %s', [AllCmds[I].Meta.Name, AllCmds[I].Meta.Summary]);
    end;

    var Frm := TForm.CreateNew(nil);
    var Ctrl := TPickerController.Create;
    try
      Frm.BorderStyle := bsNone;
      Frm.FormStyle := fsStayOnTop;
      Frm.Width := 640; Frm.Height := 420;
      Frm.Left := (Screen.Width - Frm.Width) div 2;
      Frm.Top := Max(48, Screen.Height div 6);
      ApplyModernWindow(Frm, CLR_ACCENT);

      var TopBar := TPanel.Create(Frm);
      TopBar.Parent := Frm; TopBar.Align := alTop; TopBar.Height := 52;
      TopBar.BevelOuter := bvNone; TopBar.ParentBackground := False; TopBar.Color := CLR_SURFACE;

      var Search := TEdit.Create(Frm);
      Search.Parent := TopBar; Search.BorderStyle := bsNone;
      Search.Color := CLR_INPUT; Search.Font.Name := 'Segoe UI'; Search.Font.Size := 12;
      Search.Font.Color := CLR_TEXT; Search.TextHint := 'Type to search commands or items... (Enter / Esc)';
      Search.SetBounds(14, 12, Frm.Width - 28, 28);

      var BotBar := TPanel.Create(Frm);
      BotBar.Parent := Frm; BotBar.Align := alBottom; BotBar.Height := 46;
      BotBar.BevelOuter := bvNone; BotBar.ParentBackground := False; BotBar.Color := CLR_SURFACE;

      TModernButton.CreateModern(Frm, BotBar, 'Select', Frm.Width - 196, 8, 86, 30, True, mrOk, Frm);
      TModernButton.CreateModern(Frm, BotBar, 'Cancel', Frm.Width - 102, 8, 86, 30, False, mrCancel, Frm);

      var LB := TListBox.Create(Frm);
      LB.Parent := Frm; LB.Align := alClient; LB.BorderStyle := bsNone;
      LB.Style := lbOwnerDrawFixed;
      LB.Color := CLR_BG; LB.Font.Name := 'Consolas'; LB.Font.Size := 10; LB.Font.Color := CLR_TEXT;
      LB.ItemHeight := 34;
      SetWindowTheme(LB.Handle, 'DarkMode_Explorer', nil);

      Ctrl.AllItems := ItemsArr; Ctrl.SearchEdit := Search; Ctrl.ListBox := LB; Ctrl.Form := Frm;
      Search.OnChange := Ctrl.OnSearchChange;
      Search.OnKeyDown := Ctrl.OnSearchKeyDown;
      LB.OnDblClick := Ctrl.OnListDblClick;
      LB.OnDrawItem := Ctrl.OnDrawItem;
      Frm.ActiveControl := Search;
      Ctrl.OnSearchChange(nil);

      if (Frm.ShowModal = mrOk) and (LB.ItemIndex >= 0) then
      begin
        var Selected := Trim(LB.Items[LB.ItemIndex]);
        JObj := TJSONObject.Create;
        JObj.AddPair('selected', Selected);
        Exit(TCommandResult.Ok(Selected, JObj));
      end;
      Exit(TCommandResult.Fail('Command palette cancelled'));
    finally
      Frm.Free;
      Ctrl.Free;
    end;
  end
  else if Sub = 'card' then
  begin
    EnsureVclInit;
    var Title := Args.FlagValue('title', 't', APP_NAME);
    var SubTitle := Args.FlagValue('subtitle', 's', APP_COMPANY);
    var Body := Args.FlagValue('body', 'b', Args.Positional(1, ''));
    if (Body = '') and Ctx.HasStdin then Body := Ctx.StdinText;
    var BadgeText := Args.FlagValue('badge', '', 'INFO');
    var Accent := SemanticAccent(Args.FlagValue('type', '', 'info'));

    var Frm := TForm.CreateNew(nil);
    try
      Frm.Caption := Title;
      Frm.BorderStyle := bsDialog;
      Frm.Position := poScreenCenter;
      Frm.Width := 500; Frm.Height := 290;
      ApplyModernWindow(Frm, Accent);

      var Strip := TPanel.Create(Frm);
      Strip.Parent := Frm; Strip.Align := alTop; Strip.Height := 5;
      Strip.BevelOuter := bvNone; Strip.ParentBackground := False; Strip.Color := Accent;

      var Badge := TPanel.Create(Frm);
      Badge.Parent := Frm; Badge.BevelOuter := bvNone; Badge.ParentBackground := False;
      Badge.Color := Accent; Badge.Caption := UpperCase(BadgeText);
      Badge.Font.Name := 'Segoe UI'; Badge.Font.Size := 8; Badge.Font.Style := [fsBold]; Badge.Font.Color := CLR_BG;
      Badge.SetBounds(22, 20, 76, 22);

      var L1 := TLabel.Create(Frm);
      L1.Parent := Frm; L1.Caption := Title;
      L1.Font.Name := 'Segoe UI'; L1.Font.Size := 15; L1.Font.Style := [fsBold]; L1.Font.Color := CLR_TEXT;
      L1.SetBounds(22, 48, 450, 28);

      var L2 := TLabel.Create(Frm);
      L2.Parent := Frm; L2.Caption := SubTitle;
      L2.Font.Name := 'Segoe UI'; L2.Font.Size := 9; L2.Font.Color := CLR_MUTED;
      L2.SetBounds(22, 78, 450, 20);

      var Memo := TMemo.Create(Frm);
      Memo.Parent := Frm; Memo.BorderStyle := bsNone; Memo.ReadOnly := True;
      Memo.Color := CLR_SURFACE; Memo.Font.Name := 'Segoe UI'; Memo.Font.Size := 10; Memo.Font.Color := CLR_TEXT;
      Memo.SetBounds(22, 108, 450, 96);
      Memo.Text := Body;

      TModernButton.CreateModern(Frm, Frm, 'Close', 382, 214, 90, 32, True, mrOk, Frm);

      Frm.ShowModal;
      Exit(TCommandResult.Ok('Card closed.'));
    finally
      Frm.Free;
    end;
  end
  else if Sub = 'tabs' then
  begin
    EnsureVclInit;
    var Title := Args.FlagValue('title', 't', 'AgentWinCLI Tabbed Viewer');
    var TabsSpec := Args.FlagValue('tabs', '', '');
    if TabsSpec = '' then
      Exit(TCommandResult.Fail('Usage: ui tabs --title="Report" --tabs="Overview:Hello|Logs:All OK"'));

    var Frm := TForm.CreateNew(nil);
    try
      Frm.Caption := Title;
      Frm.Width := 820; Frm.Height := 540;
      Frm.Position := poScreenCenter;
      ApplyModernWindow(Frm, CLR_ACCENT);

      var PC := TPageControl.Create(Frm);
      PC.Parent := Frm; PC.Align := alClient;

      for var Entry in TabsSpec.Split(['|']) do
      begin
        if Trim(Entry) = '' then Continue;
        var P := Entry.Split([':'], 2);
        if Length(P) = 0 then Continue;
        var TabTitle := Trim(P[0]);
        var TabBody := '';
        if Length(P) >= 2 then TabBody := StringReplace(P[1], '\n', sLineBreak, [rfReplaceAll]);
        var TS := TTabSheet.Create(PC);
        TS.PageControl := PC;
        TS.Caption := TabTitle;

        var Memo := TMemo.Create(TS);
        Memo.Parent := TS; Memo.Align := alClient; Memo.BorderStyle := bsNone;
        Memo.ScrollBars := ssBoth; Memo.ReadOnly := True;
        Memo.Color := CLR_SURFACE; Memo.Font.Name := 'Consolas'; Memo.Font.Size := 10; Memo.Font.Color := CLR_TEXT;
        Memo.Text := TabBody;
      end;

      Frm.ShowModal;
      Exit(TCommandResult.Ok('Tabs viewer closed.'));
    finally
      Frm.Free;
    end;
  end
  else if Sub = 'table' then
  begin
    EnsureVclInit;
    var Raw := '';
    var Title := Args.FlagValue('title', 't', 'AgentWinCLI Interactive Table');
    if Args.Count >= 2 then
    begin
      var P := Ctx.ResolvePath(Args.Positional(1));
      if not TFile.Exists(P) then Exit(TCommandResult.Fail('File not found: ' + P));
      Raw := TFile.ReadAllText(P, TEncoding.UTF8);
      if not Args.HasFlag('title', 't') then Title := 'Table: ' + ExtractFileName(P);
    end
    else if Ctx.HasStdin then
      Raw := Ctx.StdinText
    else
      Exit(TCommandResult.Fail('Usage: ui table [file.json] [--title="Title"] (or pipe JSON via stdin, e.g. ps --json | ui table)'));

    var JVal := TJSONObject.ParseJSONValue(Raw);
    if JVal = nil then Exit(TCommandResult.Fail('Invalid JSON input'));
    try
      var Arr: TJSONArray := nil;
      if JVal is TJSONArray then
        Arr := TJSONArray(JVal)
      else if (JVal is TJSONObject) and (TJSONObject(JVal).GetValue('data') is TJSONArray) then
        Arr := TJSONArray(TJSONObject(JVal).GetValue('data'));

      if (Arr = nil) or (Arr.Count = 0) then
        Exit(TCommandResult.Fail('JSON does not contain a non-empty array'));

      var ColList := TList<string>.Create;
      var RowList := TList<TArray<string>>.Create;
      var Frm := TForm.CreateNew(nil);
      var Ctrl := TTableFilterController.Create;
      try
        // Discover columns from first object
        if Arr.Items[0] is TJSONObject then
          for var Pair in TJSONObject(Arr.Items[0]) do
            ColList.Add(Pair.JsonString.Value)
        else
          ColList.Add('VALUE');

        for var Elem in Arr do
        begin
          var Row: TArray<string>;
          SetLength(Row, ColList.Count);
          if Elem is TJSONObject then
          begin
            for var C := 0 to ColList.Count - 1 do
            begin
              var FV := TJSONObject(Elem).GetValue(ColList[C]);
              if FV = nil then Row[C] := ''
              else if FV is TJSONNull then Row[C] := 'NULL'
              else if FV is TJSONString then Row[C] := TJSONString(FV).Value
              else Row[C] := FV.ToJSON;
            end;
          end
          else
            Row[0] := Elem.Value;
          RowList.Add(Row);
        end;

        Frm.Caption := Title;
        Frm.Width := 1040; Frm.Height := 640;
        Frm.Position := poScreenCenter;
        ApplyModernWindow(Frm, CLR_ACCENT);

        var TopBar := TPanel.Create(Frm);
        TopBar.Parent := Frm; TopBar.Align := alTop; TopBar.Height := 48;
        TopBar.BevelOuter := bvNone; TopBar.ParentBackground := False; TopBar.Color := CLR_SURFACE;

        var Search := TEdit.Create(Frm);
        Search.Parent := TopBar; Search.BorderStyle := bsNone;
        Search.Color := CLR_INPUT; Search.Font.Color := CLR_TEXT; Search.Font.Size := 11;
        Search.TextHint := 'Filter rows across all columns...';
        Search.SetBounds(14, 10, Frm.Width - 28, 28);
        Search.Anchors := [akLeft, akTop, akRight];

        var StatusBar := TPanel.Create(Frm);
        StatusBar.Parent := Frm; StatusBar.Align := alBottom; StatusBar.Height := 26;
        StatusBar.BevelOuter := bvNone; StatusBar.ParentBackground := False; StatusBar.Color := CLR_BG;
        var StatusLbl := TLabel.Create(Frm);
        StatusLbl.Parent := StatusBar; StatusLbl.Font.Size := 8; StatusLbl.Font.Color := CLR_MUTED;
        StatusLbl.SetBounds(12, 5, 600, 18);

        var Grid := TStringGrid.Create(Frm);
        Grid.Parent := Frm; Grid.Align := alClient; Grid.BorderStyle := bsNone;
        Grid.Color := CLR_BG; Grid.DefaultDrawing := False; Grid.DefaultRowHeight := 30;
        Grid.FixedCols := 0; Grid.Options := Grid.Options + [goColSizing, goRowSelect];
        Grid.OnDrawCell := ModernUx.OnDrawGridCell;
        SetWindowTheme(Grid.Handle, 'DarkMode_Explorer', nil);

        Ctrl.Headers := ColList.ToArray;
        Ctrl.AllRows := RowList.ToArray;
        Ctrl.SearchEdit := Search;
        Ctrl.Grid := Grid;
        Ctrl.StatusLbl := StatusLbl;
        Search.OnChange := Ctrl.OnFilterChange;
        Ctrl.OnFilterChange(nil);
        for var C := 0 to Grid.ColCount - 1 do Grid.ColWidths[C] := 160;
        Frm.ActiveControl := Search;

        Frm.ShowModal;
        Exit(TCommandResult.Ok(Format('Displayed %d JSON row(s) in interactive table.', [RowList.Count])));
      finally
        Frm.Free;
        Ctrl.Free;
        RowList.Free;
        ColList.Free;
      end;
    finally
      JVal.Free;
    end;
  end
  else if Sub = 'preview' then
  begin
    EnsureVclInit;
    if Args.Count < 2 then Exit(TCommandResult.Fail('Usage: ui preview <image.png|jpg|bmp|gif> [--title=...]'));
    var ImgPath := Ctx.ResolvePath(Args.Positional(1));
    if not TFile.Exists(ImgPath) then Exit(TCommandResult.Fail('Image not found: ' + ImgPath));

    var Frm := TForm.CreateNew(nil);
    try
      Frm.Caption := Args.FlagValue('title', 't', 'Preview: ' + ExtractFileName(ImgPath));
      Frm.Width := 920; Frm.Height := 640;
      Frm.Position := poScreenCenter;
      ApplyModernWindow(Frm, CLR_ACCENT);

      var Img := TImage.Create(Frm);
      Img.Parent := Frm; Img.Align := alClient;
      Img.Proportional := True; Img.Center := True; Img.Stretch := True;
      Img.Picture.LoadFromFile(ImgPath);

      AddStatusFooter(Frm, Format('%s  |  %dx%d  |  %s  |  Esc to close',
        [ExtractFileName(ImgPath), Img.Picture.Width, Img.Picture.Height, FormatBytes(TFile.GetSize(ImgPath))]));

      Frm.ShowModal;
      Exit(TCommandResult.Ok('Preview closed.'));
    finally
      Frm.Free;
    end;
  end
  else if Sub = 'log' then
  begin
    EnsureVclInit;
    if Args.Count < 2 then Exit(TCommandResult.Fail('Usage: ui log <file.log> [--title="Live Log"]'));
    var LogPath := Ctx.ResolvePath(Args.Positional(1));
    if not TFile.Exists(LogPath) then Exit(TCommandResult.Fail('Log file not found: ' + LogPath));

    var Frm := TForm.CreateNew(nil);
    var Ctrl := TLogTailController.Create;
    try
      Frm.Caption := Args.FlagValue('title', 't', 'Live Log: ' + ExtractFileName(LogPath));
      Frm.Width := 960; Frm.Height := 620;
      Frm.Position := poScreenCenter;
      ApplyModernWindow(Frm, CLR_ACCENT);

      var Bar := TPanel.Create(Frm);
      Bar.Parent := Frm; Bar.Align := alBottom; Bar.Height := 44;
      Bar.BevelOuter := bvNone; Bar.ParentBackground := False; Bar.Color := CLR_SURFACE;

      var BtnPause := TModernButton.CreateModern(Frm, Bar, 'Pause', 14, 7, 90, 30, False, mrNone, Frm);
      BtnPause.OnClick := Ctrl.OnTogglePause;
      var BtnClose := TModernButton.CreateModern(Frm, Bar, 'Close', Frm.Width - 104, 7, 90, 30, True, mrOk, Frm);
      BtnClose.Anchors := [akRight, akBottom];

      var Memo := TMemo.Create(Frm);
      Memo.Parent := Frm; Memo.Align := alClient; Memo.BorderStyle := bsNone;
      Memo.ReadOnly := True; Memo.ScrollBars := ssBoth; Memo.WordWrap := False;
      Memo.Color := CLR_BG; Memo.Font.Name := 'Consolas'; Memo.Font.Size := 10; Memo.Font.Color := CLR_TEXT;
      SetWindowTheme(Memo.Handle, 'DarkMode_Explorer', nil);

      Ctrl.FilePath := LogPath; Ctrl.Memo := Memo; Ctrl.Paused := False; Ctrl.LastSize := -1; Ctrl.BtnPause := BtnPause;
      Ctrl.OnTick(nil);

      var Tmr := TTimer.Create(Frm);
      Tmr.Interval := Max(100, Args.FlagInt('interval', 'i', 500));
      Tmr.OnTimer := Ctrl.OnTick;
      Tmr.Enabled := True;

      Frm.ShowModal;
      Exit(TCommandResult.Ok('Log viewer closed.'));
    finally
      Frm.Free;
      Ctrl.Free;
    end;
  end
  else if (Sub = 'launcher') or (Sub = 'studio') then
  begin
    EnsureVclInit;
    var Frm := TForm.CreateNew(nil);
    var Ctrl := TLauncherController.Create;
    try
      Ctrl.Ctx := Ctx;
      Frm.Caption := Args.FlagValue('title', 't', Format('%s Desktop Studio v%s — %s', [APP_NAME, APP_VERSION, APP_COMPANY]));
      Frm.Width := 1100; Frm.Height := 680;
      Frm.Position := poScreenCenter;
      ApplyModernWindow(Frm, CLR_ACCENT);

      // Top command bar
      var TopBar := TPanel.Create(Frm);
      TopBar.Parent := Frm; TopBar.Align := alTop; TopBar.Height := 52;
      TopBar.BevelOuter := bvNone; TopBar.ParentBackground := False; TopBar.Color := CLR_SURFACE;

      var CmdEd := TEdit.Create(Frm);
      CmdEd.Parent := TopBar; CmdEd.BorderStyle := bsNone;
      CmdEd.Color := CLR_INPUT; CmdEd.Font.Name := 'Consolas'; CmdEd.Font.Size := 11; CmdEd.Font.Color := CLR_TEXT;
      CmdEd.TextHint := 'Type any awcli command (e.g. ls src, ps, sysinfo, db drivers, agent status) and press Enter...';
      CmdEd.SetBounds(14, 12, Frm.Width - 124, 28);
      CmdEd.Anchors := [akLeft, akTop, akRight];
      CmdEd.OnKeyDown := Ctrl.OnCmdKeyDown;

      var BtnRun := TModernButton.CreateModern(Frm, TopBar, 'Run', Frm.Width - 98, 11, 84, 30, True, mrNone, Frm);
      BtnRun.Anchors := [akTop, akRight];
      BtnRun.OnClick := Ctrl.OnRunClick;

      // Left sidebar
      var Side := TPanel.Create(Frm);
      Side.Parent := Frm; Side.Align := alLeft; Side.Width := 190;
      Side.BevelOuter := bvNone; Side.ParentBackground := False; Side.Color := CLR_SURFACE;

      var B1 := TModernButton.CreateModern(Frm, Side, 'System Info', 12, 16, 166, 34, False, mrNone, Frm); B1.OnClick := Ctrl.OnQuickSysInfo;
      var B2 := TModernButton.CreateModern(Frm, Side, 'Processes (ps)', 12, 58, 166, 34, False, mrNone, Frm); B2.OnClick := Ctrl.OnQuickPs;
      var B3 := TModernButton.CreateModern(Frm, Side, 'Listening Ports', 12, 100, 166, 34, False, mrNone, Frm); B3.OnClick := Ctrl.OnQuickPorts;
      var B4 := TModernButton.CreateModern(Frm, Side, 'Workspace Scan', 12, 142, 166, 34, False, mrNone, Frm); B4.OnClick := Ctrl.OnQuickProject;
      var B5 := TModernButton.CreateModern(Frm, Side, 'AI Agent Brain', 12, 184, 166, 34, False, mrNone, Frm); B5.OnClick := Ctrl.OnQuickBrain;
      var B6 := TModernButton.CreateModern(Frm, Side, 'All Commands', 12, 226, 166, 34, False, mrNone, Frm); B6.OnClick := Ctrl.OnQuickHelp;

      // Main output pane
      var OutMemo := TMemo.Create(Frm);
      OutMemo.Parent := Frm; OutMemo.Align := alClient; OutMemo.BorderStyle := bsNone;
      OutMemo.ReadOnly := True; OutMemo.ScrollBars := ssBoth; OutMemo.WordWrap := False;
      OutMemo.Color := CLR_BG; OutMemo.Font.Name := 'Consolas'; OutMemo.Font.Size := 10; OutMemo.Font.Color := CLR_TEXT;
      SetWindowTheme(OutMemo.Handle, 'DarkMode_Explorer', nil);

      Ctrl.CmdEdit := CmdEd;
      Ctrl.OutMemo := OutMemo;
      AddStatusFooter(Frm, Format('%s v%s  |  %s (%s)  |  Esc to close', [APP_NAME, APP_VERSION, APP_AUTHOR, APP_COMPANY]));
      Frm.ActiveControl := CmdEd;
      Ctrl.RunCmd('sysinfo');

      Frm.ShowModal;
      Exit(TCommandResult.Ok('Desktop Studio closed.'));
    finally
      Frm.Free;
      Ctrl.Free;
    end;
  end;

  Result := TCommandResult.Fail('Unknown ui subcommand: ' + Sub);
end;

procedure RegisterUiCommands;
var
  Reg: TCommandRegistry;
  M: TCommandMeta;
begin
  Reg := TCommandRegistry.Instance;

  M := Default(TCommandMeta);
  M.Name := 'ui'; M.Category := 'vcl-ui';
  M.Summary := 'Modern Win11 Fluent VCL UI toolkit: msg, confirm, prompt, pick, multi, palette, card, tabs, form, table, preview, log, studio/launcher, color, font, open, save, folder, view, edit, json, grid, diff, progress, toast, dashboard, about, screenshot, monitors, windows, focus, window';
  M.Usage := 'ui <msg|confirm|prompt|pick|multi|palette|card|tabs|form|table|preview|log|studio|color|font|open|save|folder|view|edit|json|grid|diff|progress|toast|dashboard|about|screenshot|monitors|windows|focus|window> [args...]';
  M.Examples := [
    'ui msg "Build complete!" --title="AgentWinCLI"',
    'ui prompt "Enter branch name:" --default="main" --json',
    'ui pick --items="Win64,Win32,Linux64" --title="Select Platform"',
    'ui view README.md',
    'ui grid export.csv',
    'ui screenshot --out=desktop.png',
    'ui windows --filter="Studio" --json'
  ];
  Reg.RegisterCommand(M, CmdUi);
end;

initialization

finalization
  FreeAndNil(GModernUx);

end.
