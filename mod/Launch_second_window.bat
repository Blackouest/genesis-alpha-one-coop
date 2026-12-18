@echo off
rem Game window for local co-op tests (test copy only). Usage: Launch_second_window.bat [suffix]
rem Each suffix gets its own save folder %LOCALAPPDATA%\Genesis_EGS\Saved_<suffix> (engine option
rem -saveddirsuffix), so the tests never write the real saves. The first run copies the real saves
rem and settings there; the real folder is only read.
setlocal
cd /d "%~dp0"
set "SUFFIX=%~1"
if "%SUFFIX%"=="" set "SUFFIX=Coop"
set "REAL=%LOCALAPPDATA%\Genesis_EGS\Saved"
set "MINE=%LOCALAPPDATA%\Genesis_EGS\Saved_%SUFFIX%"
if not exist "%MINE%\SaveGames" (
  robocopy "%REAL%\SaveGames" "%MINE%\SaveGames" /E /NJH /NJS /NFL /NDL >nul
  robocopy "%REAL%\Config" "%MINE%\Config" /E /NJH /NJS /NFL /NDL >nul
)
start "" "Genesis-Win64-Shipping.exe" -windowed -ResX=1280 -ResY=720 -nosplash -saveddirsuffix=%SUFFIX%
