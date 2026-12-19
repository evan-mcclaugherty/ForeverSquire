@echo off
setlocal
cd /d "%~dp0"
set /p NAME=Name of the friend (as you want it to show on the server):
if "%NAME%"=="" exit /b 1
echo.
echo Registering %NAME% on the server and building their copy (about two minutes)...
python build_app.py --invite %NAME%
if errorlevel 1 (
  echo.
  echo Something failed. Is Arthas Forever running from the dist folder? Close it and try again.
  pause
  exit /b 1
)
echo.
echo Done. The zip for %NAME% is selected in the folder that just opened. Send it to %NAME% and nobody else:
echo it is tied to the first computer it runs on.
timeout /t 10 >nul
endlocal
