#ifndef Bundle
  #error Compile with /DBundle=<staged application directory>.
#endif
[Setup]
AppId={{837EE275-2577-4B71-B4BF-CAA630943487}
AppName=FocusFlow
AppVersion=1.0.1
AppVerName=FocusFlow 1.0.1
AppPublisher=FocusFlow contributors
DefaultDirName={localappdata}\Programs\FocusFlow Desktop
DefaultGroupName=FocusFlow
DisableDirPage=no
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
UninstallDisplayIcon={app}\FocusFlow.exe
UninstallDisplayName=FocusFlow 1.0.1
SetupIconFile=..\..\..\windows\runner\resources\app_icon.ico
OutputBaseFilename=FocusFlow-1.0.1-Windows-x64-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
CloseApplicationsFilter=FocusFlow.exe
RestartApplications=no
VersionInfoCompany=FocusFlow contributors
VersionInfoDescription=FocusFlow 1.0.1 Setup
VersionInfoProductName=FocusFlow
VersionInfoVersion=1.0.1.0
VersionInfoProductVersion=1.0.1.0

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Files]
Source: "{#Bundle}\*"; DestDir: "{app}"; Excludes: "portable.flag"; Flags: ignoreversion recursesubdirs createallsubdirs

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Icons]
Name: "{userprograms}\FocusFlow\FocusFlow"; Filename: "{app}\FocusFlow.exe"; WorkingDir: "{app}"
Name: "{userdesktop}\FocusFlow"; Filename: "{app}\FocusFlow.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Code]
function DirectoryConflict(Path: String): Boolean;
var
  ExistingUninstaller: String;
begin
  Path := AddBackslash(Path);
  Result := FileExists(Path + 'portable.flag') or
    DirExists(Path + 'FocusFlow-Data') or
    DirExists(Path + 'FocusFlow-R2-PreviewData');
  if Result or not FileExists(Path + 'FocusFlow.exe') then exit;
  Result := not RegQueryStringValue(HKCU,
    'Software\Microsoft\Windows\CurrentVersion\Uninstall\{837EE275-2577-4B71-B4BF-CAA630943487}_is1',
    'InstallLocation', ExistingUninstaller) or
    (CompareText(AddBackslash(ExistingUninstaller), Path) <> 0);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := '';
  if DirectoryConflict(WizardDirValue) then
    Result := 'Choose a new folder. This folder contains an older or portable copy of FocusFlow.';
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  I: Integer;
  Value: String;
  Names: TArrayOfString;
  Key: String;
begin
  if CurUninstallStep <> usPostUninstall then exit;
  Key := 'Software\Microsoft\Windows\CurrentVersion\Run';
  if RegGetValueNames(HKCU, Key, Names) then
    for I := 0 to GetArrayLength(Names) - 1 do
      if (Pos('FocusFlow.Desktop.', Names[I]) = 1) and
         RegQueryStringValue(HKCU, Key, Names[I], Value) and
         (CompareText(Value, '"' + ExpandConstant('{app}\FocusFlow.exe') + '"') = 0) then
        RegDeleteValue(HKCU, Key, Names[I]);
end;
