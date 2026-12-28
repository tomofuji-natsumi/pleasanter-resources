@echo off
rem Run a command, keep the full log in .claude-cache\last-run.log, and print only a short excerpt.
rem   failure: error-like lines with their surrounding lines, plus the tail. success: the last 3 lines.
rem Usage: tools\test\run-filtered.bat <command> [args...]
rem   e.g. tools\test\run-filtered.bat npx eslint src/
rem        tools\test\run-filtered.bat npm test
rem Env:  FILTER_PATTERN (regex) / FILTER_MAX (max lines, default 50)
setlocal

if "%~1"=="" (
  echo Usage: %~nx0 ^<command^> [args...]
  exit /b 2
)

if not defined FILTER_PATTERN set "FILTER_PATTERN=error|fail|warn|exception|\u30a8\u30e9\u30fc|\u5931\u6557|\u4f8b\u5916|\u8b66\u544a"
if not defined FILTER_MAX set "FILTER_MAX=50"

set "WORKDIR=%~dp0..\..\.claude-cache"
set "LOG=%WORKDIR%\last-run.log"
if not exist "%WORKDIR%" mkdir "%WORKDIR%"

call %* > "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"

if not "%RC%"=="0" echo NG: exit %RC% - matched lines with context ^(max %FILTER_MAX%^), full log: %LOG%

rem Mask secret-like values in the log, then on failure print error/fail lines first (tail if nothing matched).
powershell -NoProfile -Command "$b = [IO.File]::ReadAllBytes($env:LOG); try { $t = (New-Object Text.UTF8Encoding($false, $true)).GetString($b) } catch { $t = [Text.Encoding]::GetEncoding(932).GetString($b) }; $l = @($t.TrimStart([char]0xFEFF).TrimEnd([char]10).Split([char]10) | ForEach-Object { $_.TrimEnd([char]13) }); $m = @($l | ForEach-Object { $_ -replace 'AKIA[0-9A-Z]{16}','****' -replace 'gh[pousr]_[A-Za-z0-9]{36,}','****' -replace 'xox[baprs]-[A-Za-z0-9-]{10,}','****' -replace '(?i)(bearer\s+)[\w.~+/=-]{8,}','$1****' -replace '(?i)((password|passwd|pwd|secret|token|api[_-]?key)[\w-]*[''\x22]?\s*[:=]\s*[''\x22]?)(?!bearer)[^\s''\x22;,&]{6,}','$1****' }); if (($m -join [char]10) -cne ($l -join [char]10)) { Set-Content -LiteralPath $env:LOG -Value $m -Encoding UTF8 }; if ($env:RC -eq '0') { $m | Select-Object -Last 3 } elseif ($m.Count) { $ok = '^\s*([\u2713\u2714\u25b6\ufe63\u2193]|ok \d+|# Subtest:)'; $bad = '^\s*(not ok |[\u2716\u2715\u00d7] )'; $hit = @(0..($m.Count - 1) | Where-Object { ($m[$_] -match $env:FILTER_PATTERN -or $m[$_] -match $bad) -and $m[$_] -notmatch $ok }); if ($hit.Count -eq 0) { $m | Select-Object -Last 20 } else { $max = [int]$env:FILTER_MAX; $keep = @{}; for ($i = [Math]::Max(0, $m.Count - 8); $i -lt $m.Count; $i++) { $keep[$i] = 1 }; $top = 'error|fail|exception|\u30a8\u30e9\u30fc|\u5931\u6557|\u4f8b\u5916'; $ordered = @($hit | Where-Object { $m[$_] -match $top -or $m[$_] -match $bad }) + @($hit | Where-Object { $m[$_] -notmatch $top -and $m[$_] -notmatch $bad }); foreach ($i in $ordered) { foreach ($j in @($i, ($i + 1), ($i + 2), ($i + 3), ($i - 1))) { if ($j -ge 0 -and $j -lt $m.Count -and $keep.Count -lt $max -and $m[$j] -notmatch $ok) { $keep[$j] = 1 } } }; $keep.Keys | Sort-Object | ForEach-Object { $m[$_] } } }"

if "%RC%"=="0" echo OK: exit 0 ^(full log: %LOG%^)

exit /b %RC%
