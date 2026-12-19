@echo off
setlocal
cd /d "%~dp0"
python -m pip install --quiet pyinstaller lupa
python build_app.py %*
if errorlevel 1 (
  echo.
  echo Build failed. Python 3.10 or newer with tkinter is required, plus: pip install pyinstaller lupa
  pause
)
endlocal
