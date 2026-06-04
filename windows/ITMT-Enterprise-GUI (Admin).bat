@echo off
REM Launch ITMT Enterprise GUI elevated (prompts UAC)
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
 "Start-Process powershell.exe -Verb RunAs -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','\"%~dp0itmt-enterprise-gui.ps1\"'"
