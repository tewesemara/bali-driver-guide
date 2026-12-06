@echo off
setlocal
set "BDG_SITE=https://driver.kingdombali.com/"
set "BDG_BROWSER=%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe"
if not exist "%BDG_BROWSER%" set "BDG_BROWSER=%ProgramFiles%\Microsoft\Edge\Application\msedge.exe"
if not exist "%BDG_BROWSER%" set "BDG_BROWSER=%LocalAppData%\Microsoft\Edge\Application\msedge.exe"
if not exist "%BDG_BROWSER%" set "BDG_BROWSER=%ProgramFiles%\Google\Chrome\Application\chrome.exe"
if not exist "%BDG_BROWSER%" set "BDG_BROWSER=%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe"
if not exist "%BDG_BROWSER%" set "BDG_BROWSER=%LocalAppData%\Google\Chrome\Application\chrome.exe"
if not exist "%BDG_BROWSER%" goto manual

powershell.exe -NoLogo -NoProfile -NonInteractive -Command ^
 "$ErrorActionPreference = 'Stop';" ^
 "$folder = Join-Path $env:LOCALAPPDATA 'Bali Driver Guide';" ^
 "$icon = Join-Path $folder 'BDG.ico'; $hash = '6CA51F48BFC6461E56277B0CA4146F33CCAE2264E30C1250E3CAAE2B2EA27D5B';" ^
 "New-Item -Path $folder -ItemType Directory -Force | Out-Null;" ^
 "if (!(Test-Path -LiteralPath $icon) -or (Get-FileHash -LiteralPath $icon).Hash -ne $hash) {" ^
 "  $tempIcon = Join-Path $folder ([guid]::NewGuid().ToString() + '.ico');" ^
 "  try {" ^
 "    Invoke-WebRequest -Uri ($env:BDG_SITE + 'unduh/BDG.ico') -UseBasicParsing -TimeoutSec 20 -OutFile $tempIcon;" ^
 "    if ((Get-FileHash -LiteralPath $tempIcon).Hash -ne $hash) { throw 'Ikon BDG tidak valid.' }" ^
 "    Move-Item -LiteralPath $tempIcon -Destination $icon -Force;" ^
 "  } finally { Remove-Item -LiteralPath $tempIcon -ErrorAction SilentlyContinue }" ^
 "};" ^
 "$desktop = [Environment]::GetFolderPath('DesktopDirectory');" ^
 "if (!(Test-Path -LiteralPath $desktop -PathType Container)) { throw 'Folder desktop tidak ditemukan.' };" ^
 "$shell = New-Object -ComObject WScript.Shell;" ^
 "$shortcut = $shell.CreateShortcut((Join-Path $desktop 'Bali Driver Guide.lnk'));" ^
 "$shortcut.TargetPath = $env:BDG_BROWSER;" ^
 "$shortcut.Arguments = '--app=' + $env:BDG_SITE;" ^
 "$shortcut.IconLocation = $icon + ',0';" ^
 "$shortcut.Description = 'Buka Bali Driver & Guide';" ^
 "$shortcut.Save();"
if errorlevel 1 goto manual

start "" "%BDG_BROWSER%" --app=%BDG_SITE%
exit /b 0

:manual
echo Pintasan BDG belum dapat dibuat. Panduan pemasangan akan dibuka.
start "" "%BDG_SITE%install.html#windows"
pause
exit /b 1
