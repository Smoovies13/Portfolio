@echo off
setlocal
rem Street Lights source helper for a Windows PC with installed Godot 4.8.
rem Usage: tools\StreetLights.cmd play "C:\path\Godot_v4.8-stable_win64_console.exe"
rem        tools\StreetLights.cmd export "C:\path\Godot_v4.8-stable_win64_console.exe"
set "ACTION=%~1"
if not defined ACTION set "ACTION=play"
set "GODOT=%~2"
if not defined GODOT set "GODOT=godot"
if /I not "%ACTION%"=="play" if /I not "%ACTION%"=="export" (
  echo Usage: %~nx0 play^|export [path-to-Godot-4.8-exe]
  exit /b 2
)
"%GODOT%" --version | findstr /B /C:"4.8.stable" >nul
if errorlevel 1 (
  echo Godot 4.8 stable not found. Install it and pass the full path as argument 2.
  exit /b 2
)
pushd "%~dp0.."
if errorlevel 1 exit /b 2
if /I "%ACTION%"=="export" (
  if not exist "%APPDATA%\Godot\export_templates\4.8.stable\windows_release_x86_64.exe" (
    echo Matching Windows export template not found in the usual Godot data folder.
    echo Open Godot ^> Editor ^> Manage Export Templates and install the 4.8 stable templates.
    popd
    exit /b 3
  )
)
"%GODOT%" --headless --path . --editor --import --quit
if errorlevel 1 (
  echo Project import failed; open the project in Godot to inspect the error.
  popd
  exit /b 4
)
if /I "%ACTION%"=="play" (
  "%GODOT%" --path .
  if errorlevel 1 (
    popd
    exit /b 5
  )
) else (
  if not exist builds mkdir builds
  if exist "builds/StreetLights_v0.3.0.exe" (
    echo A v0.3.0 executable already exists. Move it elsewhere before exporting again.
    popd
    exit /b 6
  )
  "%GODOT%" --headless --path . --export-release "Windows Desktop" "builds/StreetLights_v0.3.0.exe"
  if errorlevel 1 (
    echo Export failed; check the Godot console output.
    popd
    exit /b 5
  )
  if not exist "builds/StreetLights_v0.3.0.exe" (
    echo Export did not produce the expected executable.
    popd
    exit /b 5
  )
)
popd
exit /b 0
