; The installer of Crystall for Windows (Inno Setup 6.6 or newer). Built by .github/workflows/pc.yml:
;   ISCC /DVersion=0.2.17 /DFiles=<published folder> /O<where to> Crystall.iss
; Only for the user who runs it, so Windows asks for no administrator.
[Setup]
AppId={{6E0B2B0C-5C1D-4C62-9C1B-2F1D0C7E5A96}
AppName=Crystall for Windows
AppVersion={#Version}
AppVerName=Crystall for Windows
AppPublisher=Crystall
AppPublisherURL=https://nichtpio1.github.io/crystall-ios/
VersionInfoVersion={#Version}
DefaultDirName={autopf}\Crystall
DisableProgramGroupPage=yes
DisableDirPage=auto
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
OutputBaseFilename=Crystall-Setup
SetupIconFile=..\Crystall\Assets\Crystall.ico
UninstallDisplayIcon={app}\Crystall.exe
LicenseFile=..\..\LICENSE
WizardStyle=modern dark
Compression=lzma2/max
SolidCompression=yes
CloseApplications=force
RestartApplications=no

[Languages]
Name: en; MessagesFile: compiler:Default.isl
Name: de; MessagesFile: compiler:Languages\German.isl

[CustomMessages]
en.Settings=Also delete Crystall's settings and pairings? World backups, screenshots and clips stay.
de.Settings=Auch die Einstellungen und Kopplungen von Crystall löschen? Welt-Backups, Screenshots und Clips bleiben.
en.Running=Crystall is still open. Close it (also the icon next to the clock) and try again.
de.Running=Crystall ist noch geöffnet. Schließe es (auch das Symbol neben der Uhr) und versuche es noch einmal.

[Tasks]
Name: desktop; Description: "{cm:CreateDesktopIcon}"

; What an older version had and this one does not
[InstallDelete]
Type: files; Name: "{app}\*.dll"

[Files]
Source: "{#Files}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\Crystall"; Filename: "{app}\Crystall.exe"
Name: "{autodesktop}\Crystall"; Filename: "{app}\Crystall.exe"; Tasks: desktop

[Run]
Filename: "{app}\Crystall.exe"; Description: "{cm:LaunchProgram,Crystall}"; Flags: nowait postinstall skipifsilent
; An update from inside the app: open it again
Filename: "{app}\Crystall.exe"; Flags: nowait; Check: FromApp

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "Crystall"; Flags: dontcreatekey uninsdeletevalue

[Code]
const Open = 'CrystallForWindows';

function FromApp: Boolean;
begin
  Result := ExpandConstant('{param:fromapp|0}') = '1';
end;

{ The app closes itself for an update: give it a moment }
function StillOpen(Tries: Integer): Boolean;
begin
  while (Tries > 0) and CheckForMutexes(Open) do begin
    Sleep(200);
    Tries := Tries - 1;
  end;
  Result := CheckForMutexes(Open);
end;

function InitializeSetup: Boolean;
begin
  Result := True;
  if WizardSilent then begin
    if StillOpen(75) then Result := False;
  end else
    while Result and StillOpen(1) do
      Result := MsgBox(CustomMessage('Running'), mbError, MB_RETRYCANCEL) = IDRETRY;
end;

function InitializeUninstall: Boolean;
begin
  Result := True;
  if UninstallSilent then Result := not StillOpen(75)
  else
    while Result and StillOpen(1) do
      Result := MsgBox(CustomMessage('Running'), mbError, MB_RETRYCANCEL) = IDRETRY;
end;

procedure CurUninstallStepChanged(Step: TUninstallStep);
begin
  if (Step = usPostUninstall) and not UninstallSilent and DirExists(ExpandConstant('{userappdata}\Crystall')) then
    if MsgBox(CustomMessage('Settings'), mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then begin
      DeleteFile(ExpandConstant('{userappdata}\Crystall\settings.json'));
      RemoveDir(ExpandConstant('{userappdata}\Crystall'));
    end;
end;
