unit uCmdRegistry;

interface

procedure RegisterAllCommands;

implementation

uses
  uCmdFilesystem, uCmdCode, uCmdSystem, uCmdWindows, uCmdDatabase, uCmdUi, uCmdDev, uCmdAgent, uMcpServer;

procedure RegisterAllCommands;
begin
  RegisterSystemCommands;
  RegisterFilesystemCommands;
  RegisterCodeCommands;
  RegisterWindowsCommands;
  RegisterDatabaseCommands;
  RegisterUiCommands;
  RegisterDevCommands;
  RegisterAgentCommands;
  RegisterMcpCommands;
end;

end.
