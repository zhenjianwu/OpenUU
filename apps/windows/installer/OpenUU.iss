#ifndef MyAppVersion
  #define MyAppVersion "1.12.1"
#endif

#ifndef PublishDir
  #define PublishDir "..\..\..\build\OpenUU-Windows"
#endif

#ifndef OutputDir
  #define OutputDir "..\..\..\build"
#endif

#ifndef OutputBaseFilename
  #define OutputBaseFilename "OpenUU-Windows-x64-Setup"
#endif

#define MyAppName "OpenUU"
#define MyAppPublisher "OpenUU"
#define MyAppURL "https://openuu.1kb.ren"
#define MyAppExeName "OpenUU.exe"

[Setup]
AppId={{7D5D28B8-88F0-4E19-9A62-6D18F8B41A2E}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} v{#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL=https://github.com/onekb/OpenUU/issues
AppUpdatesURL=https://github.com/onekb/OpenUU/releases/latest
DefaultDirName={autopf}\{#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename={#OutputBaseFilename}
SetupIconFile=..\OpenUUApp\Resources\AppIcon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}
Compression=lzma2/fast
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
VersionInfoVersion={#MyAppVersion}.0
VersionInfoCompany={#MyAppPublisher}
VersionInfoDescription={#MyAppName} Windows Installer (Controller & Host)
VersionInfoProductName={#MyAppName}

[Languages]
Name: "chinesesimplified"; MessagesFile: "compiler:Default.isl,ChineseSimplified.isl"
Name: "chinesetraditional"; MessagesFile: "compiler:Default.isl,ChineseTraditional.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "japanese"; MessagesFile: "compiler:Languages\Japanese.isl"
Name: "korean"; MessagesFile: "compiler:Languages\Korean.isl"
Name: "german"; MessagesFile: "compiler:Languages\German.isl"
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "french"; MessagesFile: "compiler:Languages\French.isl"
Name: "brazilianportuguese"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[CustomMessages]
chinesesimplified.ShortcutComment=OpenUU - 免费开源远程控制与单应用无缝窗口工具
chinesesimplified.ServiceGroup=后台系统服务（推荐）：
chinesesimplified.InstallServiceTask=安装后台系统服务（支持开机自启、锁屏输入密码解锁与 UAC 弹窗操作）
chinesetraditional.ShortcutComment=OpenUU - 免費開源遠端控制與單應用無縫視窗工具
chinesetraditional.ServiceGroup=後台系統服務（建議）：
chinesetraditional.InstallServiceTask=安裝後台系統服務（支援開機自啟、鎖定畫面解鎖與 UAC 彈窗操作）
english.ShortcutComment=OpenUU - Free open-source remote control & seamless app windows
english.ServiceGroup=Background System Service (Recommended):
english.InstallServiceTask=Install Windows Service (enables boot auto-start, lock-screen unlock & UAC control)
japanese.ShortcutComment=OpenUU - 無料・オープンソースのリモート操作＆シームレスアプリウィンドウツール
japanese.ServiceGroup=バックグラウンドサービス（推奨）:
japanese.InstallServiceTask=Windows サービスをインストール（起動時自動待機・ロック画面解除・UAC 操作に対応）
korean.ShortcutComment=OpenUU - 무료 오픈소스 원격 제어 및 개별 앱 창 도구
korean.ServiceGroup=백그라운드 시스템 서비스(권장):
korean.InstallServiceTask=Windows 서비스 설치 (부팅 자동 시작, 잠금 화면 해제 및 UAC 제어 지원)
german.ShortcutComment=OpenUU – Kostenlose Open-Source-Fernsteuerung & nahtlose App-Fenster
german.ServiceGroup=Hintergrund-Systemdienst (Empfohlen):
german.InstallServiceTask=Windows-Dienst installieren (Autostart, Sperrbildschirm-Entsperrung & UAC-Steuerung)
spanish.ShortcutComment=OpenUU - Control remoto gratuito y de código abierto con ventanas integradas
spanish.ServiceGroup=Servicio del sistema en segundo plano (Recomendado):
spanish.InstallServiceTask=Instalar servicio de Windows (inicio automático, desbloqueo de pantalla y UAC)
french.ShortcutComment=OpenUU - Contrôle à distance gratuit et open source avec fenêtres d'applications transparentes
french.ServiceGroup=Service système en arrière-plan (Recommandé) :
french.InstallServiceTask=Installer le service Windows (démarrage auto, déverrouillage d'écran et UAC)
brazilianportuguese.ShortcutComment=OpenUU - Controle remoto gratuito e open source com janelas individuais
brazilianportuguese.ServiceGroup=Serviço de sistema em segundo plano (Recomendado):
brazilianportuguese.InstallServiceTask=Instalar serviço do Windows (inicialização automática, desbloqueio de tela e UAC)
russian.ShortcutComment=OpenUU — бесплатное удалённое управление и бесшовные окна приложений
russian.ServiceGroup=Фоновая системная служба (Рекомендуется):
russian.InstallServiceTask=Установить службу Windows (автозапуск, разблокировка экрана блокировки и UAC)

[Tasks]
Name: "installservice"; Description: "{cm:InstallServiceTask}"; GroupDescription: "{cm:ServiceGroup}"
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#PublishDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Comment: "{cm:ShortcutComment}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon; Comment: "{cm:ShortcutComment}"

[Run]
Filename: "{app}\{#MyAppExeName}"; Parameters: "--install-service --migrate-from ""{userappdata}\OpenUU"""; Tasks: installservice; Flags: runhidden waituntilterminated
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent shellexec

[UninstallRun]
Filename: "{app}\{#MyAppExeName}"; Parameters: "--uninstall-service"; RunOnceId: "UninstallOpenUUService"; Flags: runhidden waituntilterminated

[Code]
const
  EVENT_MODIFY_STATE = $0002;

function OpenEventW(dwDesiredAccess: Cardinal; bInheritHandle: BOOL; lpName: string): THandle;
  external 'OpenEventW@kernel32.dll stdcall';
function SetEvent(hEvent: THandle): BOOL;
  external 'SetEvent@kernel32.dll stdcall';
function CloseHandle(hObject: THandle): BOOL;
  external 'CloseHandle@kernel32.dll stdcall';

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  EvHandle: THandle;
  ResultCode: Integer;
begin
  Result := '';
  // Stop OpenUUService (if installed) so OpenUU.exe and native DLLs are unlocked before overwriting.
  Exec(ExpandConstant('{sys}\sc.exe'), 'stop OpenUUService', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);

  EvHandle := OpenEventW(EVENT_MODIFY_STATE, False, 'Global\OpenUU.ServiceHost.Stop.v1');
  if EvHandle <> 0 then
  begin
    SetEvent(EvHandle);
    CloseHandle(EvHandle);
  end;

  EvHandle := OpenEventW(EVENT_MODIFY_STATE, False, 'Local\OpenUU.TakeoverExit.v1');
  if EvHandle <> 0 then
  begin
    SetEvent(EvHandle);
    CloseHandle(EvHandle);
  end;

  Sleep(1200);
end;
