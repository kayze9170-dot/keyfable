[Setup]
AppId=io.github.kayze9170-dot.keyfable
AppName=Keyfable
AppVersion={#AppVersion}
AppPublisher=Keyfable
AppPublisherURL=https://github.com/kayze9170-dot/keyfable
DefaultDirName={localappdata}\Programs\Keyfable
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64os
ArchitecturesInstallIn64BitMode=x64os
MinVersion=10.0
SetupIconFile=keyfable.ico
UninstallDisplayIcon={app}\Keyfable.exe
Compression=lzma2
SolidCompression=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[Files]
Source: "{#PackageDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Keyfable"; Filename: "{app}\Keyfable.exe"; WorkingDir: "{app}"
Name: "{autodesktop}\Keyfable"; Filename: "{app}\Keyfable.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\Keyfable.exe"; Description: "{cm:LaunchProgram,Keyfable}"; WorkingDir: "{app}"; Flags: nowait postinstall skipifsilent
