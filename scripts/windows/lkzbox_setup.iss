; LkzBox Windows 正式安装程序脚本（Inno Setup 6）
; 1. 安装阶段即请求管理员权限（PrivilegesRequired=admin），并配合 lkzbox.exe 内嵌 requireAdministrator 清单，
;    确保安装与运行时均可正常加载 WinDivert 驱动（FlowTLS tcptls）与创建 TUN 虚拟网卡；
; 2. 支持覆盖升级老版本，安装前自动结束残留 lkzbox.exe / lkzbox-core.exe 进程防止文件占用失败。

#ifndef MyAppVersion
  #define MyAppVersion "2.2.7"
#endif

[Setup]
AppId={{9F4C7A2D-5B6E-4A3F-9D1C-8B2E4F1A7C3D}
AppName=LkzBox
AppVersion={#MyAppVersion}
AppPublisher=LkzBox Project
AppPublisherURL=https://github.com/luowei729/LkzBox
AppSupportURL=https://github.com/luowei729/LkzBox/issues
DefaultDirName={autopf}\LkzBox
DefaultGroupName=LkzBox
AllowNoIcons=yes
PrivilegesRequired=admin
OutputDir=..\..\dist
OutputBaseFilename=LkzBox-{#MyAppVersion}-windows-amd64-setup
SetupIconFile=..\..\assets\icons\app_icon.ico
UninstallDisplayIcon={app}\lkzbox.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=force
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Additional icons:"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\LkzBox"; Filename: "{app}\lkzbox.exe"
Name: "{group}\Uninstall LkzBox"; Filename: "{uninstallexe}"
Name: "{autodesktop}\LkzBox"; Filename: "{app}\lkzbox.exe"; Tasks: desktopicon

[Run]
; 使用 shellexec 通过 ShellExecuteEx 启动带 requireAdministrator 清单的 lkzbox.exe，
; 彻底避免 Inno Setup 默认 CreateProcess 报 code 740 (请求的操作需要提升) 弹窗。
Filename: "{app}\lkzbox.exe"; Description: "Launch LkzBox"; Flags: nowait postinstall skipifsilent shellexec

[Code]
// 覆盖升级安装前静默终止残留核心与客户端进程，避免 lkzbox-core.exe 或 WinDivert 占用导致覆盖失败
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
begin
  Exec('taskkill.exe', '/F /IM lkzbox.exe /T', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Exec('taskkill.exe', '/F /IM lkzbox-core.exe /T', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Sleep(500);
  Result := '';
end;
