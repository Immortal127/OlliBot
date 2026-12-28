#ifndef AppVersion
  #error Pass /DAppVersion=<version> from the published bot.
#endif

[Setup]
AppId=OlliBot
AppName=OlliBot
AppVersion={#AppVersion}
SetupIconFile=OlliBot.ico
WizardStyle=modern dark includetitlebar hidebevels
WizardBackColor=#201338
WizardImageBackColor=none
WizardSmallImageBackColor=none
DisableWelcomePage=no
WizardImageFile=Wizard.png
WizardSmallImageFile=Mascot.png
DefaultDirName={autopf}\OlliBot
DisableDirPage=yes
UsePreviousAppDir=no
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin
OutputDir=..\artifacts\installer
OutputBaseFilename=OlliBot-Setup-{#AppVersion}
Compression=lzma2/fast
SolidCompression=yes

[Files]
Source: "Service.ps1"; Flags: dontcopy
Source: "..\artifacts\publish\appsettings.json"; DestDir: "{app}"; Flags: onlyifdoesntexist uninsneveruninstall
Source: "..\artifacts\publish\*"; DestDir: "{app}"; Excludes: "appsettings*.json,*.db,*.db-*,*.sqlite,*.sqlite-*,*.sqlite3,*.sqlite3-*,\browsers"; Flags: ignoreversion recursesubdirs createallsubdirs

[Code]
procedure CenterWizardPage(Page: TNewNotebookPage; Artwork: TBitmapImage;
  Heading, Body: TNewStaticText);
var
  ImageSize, Margin, TextWidth: Integer;
begin
  ImageSize := ScaleX(214);
  Artwork.SetBounds((Page.ClientWidth - ImageSize) div 2,
    Page.ClientHeight - ScaleX(218), ImageSize, ImageSize);
  Margin := ScaleX(16);
  TextWidth := Page.ClientWidth - 2 * Margin;
  Heading.Alignment := taCenter;
  Heading.SetBounds(Margin, ScaleY(22), TextWidth, ScaleY(44));
  Body.Alignment := taCenter;
  Body.SetBounds(Margin, Heading.Top + Heading.Height, TextWidth,
    Artwork.Top - Heading.Top - Heading.Height);
end;

procedure InitializeWizard;
begin
  with WizardForm do begin
    CenterWizardPage(WelcomePage, WizardBitmapImage, WelcomeLabel1, WelcomeLabel2);
    CenterWizardPage(FinishedPage, WizardBitmapImage2, FinishedHeadingLabel, FinishedLabel);
  end;
end;

function RunServiceAction(Action: string): Boolean;
var
  ExitCode: Integer;
  Arguments: string;
begin
  Arguments := '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' +
    ExpandConstant('{tmp}\Service.ps1') + '" -Action ' + Action +
    ' -Executable "' + ExpandConstant('{app}\OlliBot.Bot.exe') + '"';
  Result := Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
    Arguments, '', SW_HIDE, ewWaitUntilTerminated, ExitCode) and (ExitCode = 0);
end;

function PrepareToInstall(var NeedsRestart: Boolean): string;
begin
  ExtractTemporaryFile('Service.ps1');
  if not RunServiceAction('Stop') then
    Result := 'Could not prepare the OlliBot service for installation.';
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
    if not RunServiceAction('Register') then
      RaiseException('Could not register or restart the OlliBot service.');
end;
