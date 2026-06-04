@echo off
REM One-click: stage all changes, commit with a message, and push to GitHub.
cd /d "%~dp0"

echo.
echo === ITMT commit + push ===
echo.

git status --short
echo.

set /p msg="Commit message: "
if "%msg%"=="" (
    echo No message entered - aborting.
    pause
    exit /b 1
)

git add -A
git commit -m "%msg%"
git push

echo.
echo Done.
pause
