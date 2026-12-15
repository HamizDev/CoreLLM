@echo off
setlocal EnableExtensions

rem Merge the two PeakLLM Developer IPA release parts on Windows.
rem Usage: double-click, or run from cmd in the folder containing the parts.

set "SCRIPT_DIR=%~dp0"
set "WORK_DIR="
if exist "PeakLLM-developer.ipa.part1" if exist "PeakLLM-developer.ipa.part2" set "WORK_DIR=%CD%"
if not defined WORK_DIR if exist "%SCRIPT_DIR%PeakLLM-developer.ipa.part1" if exist "%SCRIPT_DIR%PeakLLM-developer.ipa.part2" set "WORK_DIR=%SCRIPT_DIR%"
if not defined WORK_DIR (
  echo Error: prerequisite parts not found.
  echo Expected PeakLLM-developer.ipa.part1 and PeakLLM-developer.ipa.part2 in the current folder or beside this script.
  pause
  exit /b 1
)
cd /d "%WORK_DIR%"

set "EXPECT1=71bbe65be164bd3b894d41923979857882d23cbdf5bfd89d6b20131f8da399e5"
set "EXPECT2=e4900f2b4e6345a1a74faa18c07f56cad0a66dc7ba2458fea3aa6c4b4d220740"

where powershell >nul 2>&1
if not errorlevel 1 (
  echo Verifying SHA-256 checksums...
  powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $h1=(Get-FileHash -Algorithm SHA256 -LiteralPath 'PeakLLM-developer.ipa.part1').Hash.ToLower(); if($h1 -ne '%EXPECT1%'){Write-Host ('Error: SHA-256 mismatch for part1. expected %EXPECT1%, actual ' + $h1); exit 1}; $h2=(Get-FileHash -Algorithm SHA256 -LiteralPath 'PeakLLM-developer.ipa.part2').Hash.ToLower(); if($h2 -ne '%EXPECT2%'){Write-Host ('Error: SHA-256 mismatch for part2. expected %EXPECT2%, actual ' + $h2); exit 1}; Write-Host 'SHA-256 verification passed for part1 and part2.'"
  if errorlevel 1 (
    echo Re-download the parts from the v1.0.0 Release and try again.
    pause
    exit /b 1
  )
) else (
  echo Warning: PowerShell not found; skipping SHA-256 verification.
)

echo Merging parts -^> PeakLLM-developer.ipa ...
copy /b "PeakLLM-developer.ipa.part1" + "PeakLLM-developer.ipa.part2" "PeakLLM-developer.ipa" >nul
if errorlevel 1 (
  echo Error: copy failed.
  pause
  exit /b 1
)

if exist "PeakLLM-developer.ipa" (
  echo Done: %WORK_DIR%PeakLLM-developer.ipa
) else (
  echo Error: output file was not created.
  pause
  exit /b 1
)
endlocal
exit /b 0
