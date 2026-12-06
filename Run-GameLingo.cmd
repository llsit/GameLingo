@echo off
cd /d "%~dp0"
if exist gamelingo-v0.2.3.exe (
    gamelingo-v0.2.3.exe
    exit /b
)
if exist gamelingo-v0.2.2.exe (
    gamelingo-v0.2.2.exe
    exit /b
)
if exist gamelingo-v0.2.1.exe (
    gamelingo-v0.2.1.exe
    exit /b
)
if exist gamelingo-v0.2.0.exe (
    gamelingo-v0.2.0.exe
    exit /b
)
if exist gamelingo.exe (
    gamelingo.exe
) else (
    echo GameLingo prototype - close this console or press Ctrl+C to stop.
    python scripts\run-prototype.py
    if errorlevel 1 pause
)
