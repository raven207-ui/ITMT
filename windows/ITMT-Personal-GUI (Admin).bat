@echo off
REM Launch ITMT Personal GUI elevated (prompts UAC)
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
 "Start-Process powershell.exe -Verb RunAs -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','\"%~dp0itmt-personal-gui.ps1\"'"
