; U1 Scan Studio Windows installer (Inno Setup 6). Built by tools/make_dist.py --installer from the dist folder.
; Per-user install (no admin): the program in %LOCALAPPDATA%\Programs\U1 Scan Studio, scans and settings in
; %LOCALAPPDATA%\U1 Scan Studio (kept on uninstall). Python and the packages are set up at the first start
; (launch.vbs -> setup.ps1, in a console window; needs internet: ~150 MB, plus ~3 GB for model building).
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef DistDir
  #define DistDir ".."
#endif

[Setup]
AppId={{ED90AB24-1B37-49D1-ADEE-6DF554CEAE8F}
AppName=U1 Scan Studio
AppVersion={#AppVersion}
AppPublisher=dlvkz
DefaultDirName={localappdata}\Programs\U1 Scan Studio
DefaultGroupName=U1 Scan Studio
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputBaseFilename=U1ScanStudio-{#AppVersion}-setup
SetupIconFile={#DistDir}\app\icon.ico
UninstallDisplayIcon={app}\app\icon.ico
Compression=lzma2/fast
SolidCompression=no
WizardStyle=modern
ArchitecturesInstallIn64BitMode=x64compatible
ArchitecturesAllowed=x64compatible

[Tasks]
Name: "gpu"; Description: "Build 3D models on this PC (NVIDIA, or AMD Radeon RX 7000 / 9000 graphics card; 2-3 GB download)"; Check: HasNvidia or HasAmd
Name: "desktopicon"; Description: "Desktop shortcut"

[Files]
Source: "{#DistDir}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion; Excludes: ".git\*,.venv\*,.tools\*,installer_out\*,*.pyc,__pycache__\*,\setup.sh,\install.sh,\uninstall.sh,\u1-scan-studio,\docs\*,\setup_mac.sh,\requirements-gpu-mac.txt"

[Icons]
Name: "{group}\U1 Scan Studio"; Filename: "{sys}\wscript.exe"; Parameters: """{app}\launch.vbs"""; WorkingDir: "{app}"; IconFilename: "{app}\app\icon.ico"
Name: "{autodesktop}\U1 Scan Studio"; Filename: "{sys}\wscript.exe"; Parameters: """{app}\launch.vbs"""; WorkingDir: "{app}"; IconFilename: "{app}\app\icon.ico"; Tasks: desktopicon
Name: "{group}\Repair or add model building"; Filename: "{app}\setup.bat"; Parameters: "-NoShortcut -Gpu yes"; WorkingDir: "{app}"

[Run]
; setup runs at the first start, through Explorer: processes the installer starts cannot create the folder links
; uv needs (Windows error 448, "untrusted mount point")
Filename: "{win}\explorer.exe"; Parameters: """{app}\launch.vbs"""; Description: "Finish setup and start U1 Scan Studio (downloads the components, a few minutes)"; Flags: postinstall nowait

[UninstallDelete]
Type: filesandordirs; Name: "{app}\.venv"
Type: filesandordirs; Name: "{app}\.tools"
Type: filesandordirs; Name: "{app}"

[Code]
function HasNvidia: Boolean;
begin
  Result := FileExists(ExpandConstant('{sys}\nvidia-smi.exe'));
end;

function HasAmd: Boolean;   // a Radeon RX 7000 / 9000, as in setup.ps1
var i: Integer; n: String;
begin
  Result := False;
  for i := 0 to 15 do
    if RegQueryStringValue(HKLM, 'SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\' + Format('%.4d', [i]), 'DriverDesc', n) then begin
      n := Uppercase(n);
      if (Pos('RADEON RX 7', n) > 0) or (Pos('RADEON RX 9', n) > 0) or (Pos('RADEON PRO W7', n) > 0) or (Pos('RADEON AI PRO R9', n) > 0) then Result := True;
    end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var g: String;
begin
  if CurStep = ssPostInstall then begin
    if WizardIsTaskSelected('gpu') then g := 'yes' else g := 'no';
    ForceDirectories(ExpandConstant('{app}\.tools'));
    SaveStringToFile(ExpandConstant('{app}\.tools\gpu_choice.txt'), g, False);
    SaveStringToFile(ExpandConstant('{app}\.tools\setup_pending'), 'installer', False);
  end;
end;
