[Setup]
AppId=ZniwAdventureFrenchPatch
AppName=Zniw Adventure - Patch francais
AppVersion=1.0.0
CreateAppDir=no
Uninstallable=no
PrivilegesRequired=lowest
DisableWelcomePage=no
DisableProgramGroupPage=yes
WizardStyle=modern
OutputDir=build
OutputBaseFilename=ZniwAdventure-FR-Setup
Compression=lzma2
SolidCompression=yes

[Languages]
Name: "french"; MessagesFile: "compiler:Languages\French.isl"

[Files]
Source: "install.ps1"; DestDir: "{tmp}"; Flags: ignoreversion deleteafterinstall
Source: "xdelta3.exe"; DestDir: "{tmp}"; Flags: ignoreversion deleteafterinstall
Source: "..\checksums.sha256"; DestDir: "{tmp}"; Flags: ignoreversion deleteafterinstall
Source: "..\patches\*"; DestDir: "{tmp}\patches"; Flags: ignoreversion recursesubdirs deleteafterinstall
Source: "..\assets\*"; DestDir: "{tmp}\assets"; Flags: ignoreversion recursesubdirs deleteafterinstall

[Code]
var
  GamePage: TInputDirWizardPage;

procedure InitializeWizard;
begin
  GamePage := CreateInputDirPage(wpWelcome,
    'Dossier de Zniw Adventure',
    'Selectionnez le dossier dans lequel le jeu est installe.',
    'Steam : data\CTGAME.ags ; GOG : game\data\CTGAME.ags.',
    False, '');
  GamePage.Add('Dossier du jeu :');
  GamePage.Values[0] := '';
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if CurPageID = GamePage.ID then
  begin
    if not (FileExists(AddBackslash(GamePage.Values[0]) + 'data\CTGAME.ags') or
            FileExists(AddBackslash(GamePage.Values[0]) + 'game\data\CTGAME.ags')) then
    begin
      MsgBox('Impossible de trouver CTGAME.ags (Steam ou GOG) dans ce dossier.', mbError, MB_OK);
      Result := False;
    end;
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ResultCode: Integer;
  Params: String;
begin
  if CurStep = ssPostInstall then
  begin
    Params := '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' +
      ExpandConstant('{tmp}\install.ps1') + '" -GameDir "' +
      RemoveBackslashUnlessRoot(GamePage.Values[0]) + '" -BundleDir "' + ExpandConstant('{tmp}') + '"';

    if not Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
      Params, '', SW_HIDE, ewWaitUntilTerminated, ResultCode) then
      RaiseException('Impossible de lancer PowerShell : ' + SysErrorMessage(ResultCode));

    if ResultCode <> 0 then
      RaiseException('Echec du patch (code ' + IntToStr(ResultCode) +
        '). Consultez zniw-fr-install.log dans le dossier du jeu.');
  end;
end;
