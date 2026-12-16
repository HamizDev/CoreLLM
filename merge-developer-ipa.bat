@echo off
setlocal EnableExtensions

rem Merge the two CoreLLM Developer IPA release parts on Windows.
rem Usage: double-click, or run from cmd in the folder containing the parts.

set "SCRIPT_DIR=%~dp0"
set "WORK_DIR="
if exist "CoreLLM-developer.ipa.part1" if exist "CoreLLM-developer.ipa.part2" set "WORK_DIR=%CD%"
if not defined WORK_DIR if exist "%SCRIPT_DIR%CoreLLM-developer.ipa.part1" if exist "%SCRIPT_DIR%CoreLLM-developer.ipa.part2" set "WORK_DIR=%SCRIPT_DIR%"
if not defined WORK_DIR (
  echo Error: prerequisite parts not found.
  echo Expected CoreLLM-developer.ipa.part1 and CoreLLM-developer.ipa.part2 in the current folder or beside this script.
  pause
  exit /b 1
)
cd /d "%WORK_DIR%"

set "EXPECT1="0cbdb23a66ab331576d1b485479362fc8bec7a2114cf3dd9c848b97ff6b8ec39"
set "EXPECT2="d6d19cac238d75336be83e07c9e86d74f201e545f4e7eb6e9650a355998bd9ec"

where powershell >nul 2>&1
if not errorlevel 1 (
  echo Verifying SHA-256 checksums...
  powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $h1=(Get-FileHash -Algorithm SHA256 -LiteralPath 'CoreLLM-developer.ipa.part1').Hash.ToLower(); if($h1 -ne '%EXPECT1%'){Write-Host ('Error: SHA-256 mismatch for part1. expected %EXPECT1%, actual ' + $h1); exit 1}; $h2=(Get-FileHash -Algorithm SHA256 -LiteralPath 'CoreLLM-developer.ipa.part2').Hash.ToLower(); if($h2 -ne '%EXPECT2%'){Write-Host ('Error: SHA-256 mismatch for part2. expected %EXPECT2%, actual ' + $h2); exit 1}; Write-Host 'SHA-256 verification passed for part1 and part2.'"
  if errorlevel 1 (
    echo Re-download the parts from the v1.0.0 Release and try again.
    pause
    exit /b 1
  )
) else (
  echo Warning: PowerShell not found; skipping SHA-256 verification.
)

echo Merging parts -^> CoreLLM-developer.ipa ...
copy /b "CoreLLM-developer.ipa.part1" + "CoreLLM-developer.ipa.part2" "CoreLLM-developer.ipa" >nul
if errorlevel 1 (
  echo Error: copy failed.
  pause
  exit /b 1
)

if exist "CoreLLM-developer.ipa" (
  echo Done: %WORK_DIR%CoreLLM-developer.ipa
) else (
  echo Error: output file was not created.
  pause
  exit /b 1
)
endlocal
exit /b 0
