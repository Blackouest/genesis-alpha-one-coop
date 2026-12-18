@echo off
rem Starts the game for co-op with its own save folder. Usage: Jouer_coop.bat [suffix]
rem Each suffix gets its own save folder %LOCALAPPDATA%\Genesis_EGS\Saved_<suffix> (engine option
rem -saveddirsuffix), so the co-op never writes the real saves. The first run copies the real saves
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
start "" "Genesis-Win64-Shipping.exe" -saveddirsuffix=%SUFFIX%
