; ============================================================================
; 图可开单打印 · Windows 安装脚本（Inno Setup 6）
;
; 本地打包：
;   1. flutter build windows --release
;   2. iscc tool\installer\tukorder.iss     ; 需先装 Inno Setup 6
;   产物：release/tukorder-setup.exe
;
; CI 打包：见 .github/workflows/build-windows.yml
; ============================================================================

#define MyAppName       "图可开单打印"
#define MyAppNameEn     "TukOrder"
#define MyAppVersion    "1.0.7"
#define MyAppPublisher  "图可"
#define MyAppExeName    "kaidan_printer.exe"
#define MyAppId         "{{4F7C3E2A-5B92-4A4F-9A50-TUKORDER0001}"

[Setup]
AppId={#MyAppId}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} V{#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL=https://api.imageok.cn
DefaultDirName={autopf}\{#MyAppNameEn}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
OutputDir=..\..\release
OutputBaseFilename=tukorder-setup
Compression=lzma2/ultra64
SolidCompression=yes
ArchitecturesInstallIn64BitMode=x64compatible
ArchitecturesAllowed=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
WizardStyle=modern
; 安装程序/快捷方式图标：须为透明底 .ico（由 tool/generate_windows_icon.py 生成）
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}
MinVersion=10.0.17763
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "chinesesimplified"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "附加图标:"; Flags: checkedonce

[Files]
; Flutter 编译产物：整个 Release 目录（含 exe、dll、data/ 资源）。
; 通过 Excludes 排除 MSVC 链接器偶发留下的调试残留（pdb / exp / lib / ilk / iobj / ipdb），
; 这些文件运行期完全无用，但每个能占 1~10 MB。
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; \
    Excludes: "*.pdb,*.exp,*.lib,*.ilk,*.iobj,*.ipdb,*.map,*.tlog,*.lastbuildstate"; \
    Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\卸载 {#MyAppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "立即启动 {#MyAppName}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; 清理用户数据（SharedPreferences / SQLite 默认目录）— 卸载时不删，保留用户数据。
; 如需彻底清理，可取消注释：
; Type: filesandordirs; Name: "{userappdata}\com.tuke.kaidan_printer"
