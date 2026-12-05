#ifndef MyAppVersion
  #define MyAppVersion "0.0.0"
#endif

[Setup]
AppId=ZniwAdventureFrenchPatch
AppName=Zniw Adventure - Patch francais
AppVersion={#MyAppVersion}
CreateAppDir=no
Uninstallable=no
PrivilegesRequired=admin
DisableWelcomePage=no
DisableProgramGroupPage=yes
WizardStyle=modern
OutputDir=build
OutputBaseFilename=zniw-adventure-fr-windows-{#MyAppVersion}
Compression=lzma2
SolidCompression=yes

[Languages]
Name: "french"; MessagesFile: "compiler:Languages\French.isl"

[Files]
Source: "install.ps1"; DestDir: "{tmp}"; Flags: ignoreversion deleteafterinstall
Source: "xdelta3.exe"; DestDir: "{tmp}"; Flags: ignoreversion deleteafterinstall
Source: "..\checksums.sha256"; DestDir: "{tmp}"; Flags: ignoreversion deleteafterinstall
Source: "..\patches\CTGAME.steam-windows.xdelta"; DestDir: "{tmp}\patches"; Flags: ignoreversion deleteafterinstall
Source: "..\patches\CTGAME.gog-windows.xdelta"; DestDir: "{tmp}\patches"; Flags: ignoreversion deleteafterinstall
Source: "..\patches\cavefire_pl.xdelta"; DestDir: "{tmp}\patches"; Flags: ignoreversion deleteafterinstall
Source: "..\patches\endcut_pl.xdelta"; DestDir: "{tmp}\patches"; Flags: ignoreversion deleteafterinstall
Source: "..\patches\intro_a_pl.xdelta"; DestDir: "{tmp}\patches"; Flags: ignoreversion deleteafterinstall
Source: "..\assets\*"; DestDir: "{tmp}\assets"; Flags: ignoreversion recursesubdirs deleteafterinstall

[Code]
var
  GamePage: TInputDirWizardPage;

procedure InitializeWizard;
begin
  GamePage := CreateInputDirPage(wpWelcome,
    'Dossier de Zniw Adventure',
    'Selectionnez le dossier dans lequel le jeu est installe.',
    'Le dossier doit contenir CTGAME.exe et les fichiers CTGAME.001 a CTGAME.007.',
    False, '');
  GamePage.Add('Dossier du jeu :');

  { Steam's default library, then GOG's default installation directory. }
  { Users with a custom Steam library can browse to the game folder. }
  if FileExists(ExpandConstant('{pf32}\Steam\steamapps\common\Zniw Adventure\CTGAME.exe')) then
    GamePage.Values[0] := ExpandConstant('{pf32}\Steam\steamapps\common\Zniw Adventure')
  else if FileExists(GetEnv('SystemDrive') + '\GOG Games\Zniw Adventure\CTGAME.exe') then
    GamePage.Values[0] := GetEnv('SystemDrive') + '\GOG Games\Zniw Adventure'
  else
    GamePage.Values[0] := '';
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if CurPageID = GamePage.ID then
  begin
    if not FileExists(AddBackslash(GamePage.Values[0]) + 'CTGAME.exe') then
    begin
      MsgBox('Impossible de trouver CTGAME.exe dans ce dossier.', mbError, MB_OK);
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
