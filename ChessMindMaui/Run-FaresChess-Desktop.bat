@echo off
powershell -ExecutionPolicy Bypass -File "%~dp0Setup-And-Run-Windows-Desktop.ps1"
if errorlevel 1 pause
