@echo off
rem ============================================================
rem run-tests.bat  [unit^|db^|e2e^|check^|all]  [runsettings]
rem   Run the tests from the project root and write a report to
rem   .claude-artifacts\test-report\yyyyMMdd-HHmmss\
rem     (summary.txt / test-result.xlsx / coverage\ / test-result.log)
rem   Default mode: unit. Test output goes to test-result.log (not the console).
rem   Stack (auto-detected in the project root):
rem     *.sln                        -> C#   dotnet test (xUnit, coverlet)
rem     package.json + nuxt.config.* (or vue + test:unit) -> Vue  pnpm test:unit / test:db / test:api / e2e
rem     package.json                 -> JS   npm test (pnpm test if pnpm-lock.yaml exists)
rem   Mode: C#  unit = all except Category E2E/Network/Python/SeedGenerator
rem             db = Category=Database / e2e = Category=E2E / all = no filter
rem         Vue unit = test:unit / db = test:db / e2e = e2e / all = unit+db+api (no e2e)
rem         JS  unit and all = npm test / db and e2e = not supported (exit 3)
rem   Env:  TEST_TARGET = .sln or .csproj to test when the root has several .sln
rem         check = Vue/JS: typecheck and lint scripts of package.json / C#: dotnet build (not part of all)
rem         TEST_FILTER = narrow the tests. C#: part of FullyQualifiedName / Vue, JS: test file path
rem   Exit: 0=passed 1=tests failed 2=usage or environment error 3=tests not installed, 0 tests ran, or mode unsupported
rem ============================================================
setlocal EnableExtensions
pushd "%~dp0"

set "MODE=%~1"
if "%MODE%"=="" set "MODE=unit"
set "SETTINGS=%~2"
set "RC=0"
set "STACK="
set "VALID="
for %%m in (unit db e2e check all) do if /i "%MODE%"=="%%m" set "VALID=1"
if not defined VALID goto :bad_mode

rem --- detect the stack
set "SLN_COUNT=0"
for %%f in (*.sln) do set /a SLN_COUNT+=1
if not "%SLN_COUNT%"=="0" set "STACK=csharp"
if not defined STACK if exist package.json set "STACK=js"
if "%STACK%"=="js" if exist nuxt.config.* set "STACK=vue"
if not "%STACK%"=="js" goto :stack_done
findstr /c:"\"vue\":" package.json >nul 2>&1
if errorlevel 1 goto :stack_done
findstr /c:"\"test:unit\":" package.json >nul 2>&1
if not errorlevel 1 set "STACK=vue"
:stack_done
if not defined STACK goto :no_stack

rem --- prechecks (nothing is created yet)
if "%STACK%"=="csharp" if /i "%MODE%"=="check" goto :pre_build
if "%STACK%"=="csharp" goto :pre_csharp
if /i "%MODE%"=="check" goto :prepare_out
if "%STACK%"=="vue" goto :prepare_out
if /i "%MODE%"=="db" goto :unsupported
if /i "%MODE%"=="e2e" goto :unsupported
findstr /c:"\"test\"" package.json >nul 2>&1
if errorlevel 1 goto :not_installed
goto :prepare_out

:pre_build
set "TARGET=%TEST_TARGET%"
if not defined TARGET if %SLN_COUNT% GTR 1 goto :many_sln
if not defined TARGET for %%f in (*.sln) do set "TARGET=%%f"
goto :prepare_out

:pre_csharp
set "TARGET=%TEST_TARGET%"
if not defined TARGET if %SLN_COUNT% GTR 1 goto :many_sln
if not defined TARGET for %%f in (*.sln) do set "TARGET=%%f"
if defined SETTINGS if not exist "%SETTINGS%" goto :no_settings
set "RS_COUNT=0"
if not defined SETTINGS for %%f in (*.runsettings) do call :count_rs "%%f"
if %RS_COUNT% GTR 1 goto :many_rs
set "SETARG="
if defined SETTINGS set SETARG=--settings "%SETTINGS%"
set "FILTERARG="
if /i "%MODE%"=="unit" set FILTERARG=--filter "Category!=E2E&Category!=Network&Category!=Python&Category!=SeedGenerator"
if /i "%MODE%"=="db" set FILTERARG=--filter "Category=Database"
if /i "%MODE%"=="e2e" set FILTERARG=--filter "Category=E2E"
if not defined TEST_FILTER goto :prepare_out
if /i "%MODE%"=="unit" set FILTERARG=--filter "FullyQualifiedName~%TEST_FILTER%&Category!=E2E&Category!=Network&Category!=Python&Category!=SeedGenerator"
if /i "%MODE%"=="db" set FILTERARG=--filter "FullyQualifiedName~%TEST_FILTER%&Category=Database"
if /i "%MODE%"=="e2e" set FILTERARG=--filter "FullyQualifiedName~%TEST_FILTER%&Category=E2E"
if /i "%MODE%"=="all" set FILTERARG=--filter "FullyQualifiedName~%TEST_FILTER%"
goto :prepare_out

:prepare_out
for /f %%i in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss"') do set "TS=%%i"
set "OUT=%CD%\.claude-artifacts\test-report\%TS%"
set "RAW=%OUT%\raw"
set "LOG=%OUT%\test-result.log"
mkdir "%RAW%" 2>nul
echo [run-tests] stack=%STACK% mode=%MODE%
echo [run-tests] output=%OUT%
if /i "%MODE%"=="check" goto :run_check
if "%STACK%"=="csharp" goto :run_csharp
if "%STACK%"=="vue" goto :run_vue
goto :run_js

:run_check
if "%STACK%"=="csharp" goto :run_build
set "RAN=0"
set "PM=npm"
if exist pnpm-lock.yaml set "PM=pnpm"
if "%STACK%"=="vue" set "PM=pnpm"
call :check_step typecheck
call :check_step lint
if "%RAN%"=="0" goto :nothing_ran
goto :check_done

:run_build
echo [run-tests] dotnet build "%TARGET%"
dotnet build "%TARGET%" --nologo >> "%LOG%" 2>&1
if errorlevel 1 (
  set "RC=1"
  >> "%OUT%\summary.txt" echo build: failed
) else (
  >> "%OUT%\summary.txt" echo build: passed
)

:check_done
rem Mask secret-like values with the same patterns as tools\test\run-filtered.bat before printing.
if "%RC%"=="1" powershell -NoProfile -Command "Get-Content -LiteralPath $env:LOG -Encoding UTF8 | Where-Object { $_ -match 'error' } | Select-Object -First 20 | ForEach-Object { $_ -replace 'AKIA[0-9A-Z]{16}','****' -replace 'gh[pousr]_[A-Za-z0-9]{36,}','****' -replace 'xox[baprs]-[A-Za-z0-9-]{10,}','****' -replace '(?i)(bearer\s+)[\w.~+/=-]{8,}','$1****' -replace '(?i)((password|passwd|pwd|secret|token|api[_-]?key)[\w-]*[''\x22]?\s*[:=]\s*[''\x22]?)(?!bearer)[^\s''\x22;,&]{6,}','$1****' }"
echo [run-tests] summary=%OUT%\summary.txt
goto :end

:run_csharp
echo [run-tests] dotnet test "%TARGET%"
dotnet test "%TARGET%" --nologo --results-directory "%RAW%" --logger trx --collect:"XPlat Code Coverage" %SETARG% %FILTERARG% >> "%LOG%" 2>&1
if errorlevel 1 set "RC=1"
goto :report

:run_vue
set "RAN=0"
if /i "%MODE%"=="unit" call :vue_step test:unit unit 1
if /i "%MODE%"=="db" call :vue_step test:db db 0
if /i "%MODE%"=="e2e" call :vue_step e2e e2e 0
if /i "%MODE%"=="all" call :vue_step test:unit unit 1
if /i "%MODE%"=="all" call :vue_step test:db db 0
if /i "%MODE%"=="all" call :vue_step test:api api 0
if "%RAN%"=="0" goto :nothing_ran
goto :report

:run_js
set "PM=npm"
if exist pnpm-lock.yaml set "PM=pnpm"
echo [run-tests] %PM% test
rem Plain "node --test" with npm: also write JUnit XML so the report can list each test.
rem The reporter flags must come before the test file path.
set "JSARGS="
if "%PM%"=="npm" findstr /r /c:"\"test\": *\"node --test\"" package.json >nul 2>&1 && set JSARGS=--test-reporter=spec --test-reporter-destination=stdout --test-reporter=junit --test-reporter-destination="%RAW%\unit.junit.xml"
rem A "node --test <paths>" script would run its fixed paths as well as TEST_FILTER,
rem so the helper calls node directly. Exit 100 = it cannot, run the script as usual.
if not defined TEST_FILTER goto :run_js_script
if not exist "tools\test\narrow-node-test.cjs" goto :run_js_script
node "tools\test\narrow-node-test.cjs" %PM% "%RAW%\unit.junit.xml" >> "%LOG%" 2>&1
set "NRC=%errorlevel%"
if "%NRC%"=="100" goto :run_js_script
if not "%NRC%"=="0" set "RC=1"
goto :report

:run_js_script
if defined TEST_FILTER (
  call %PM% test -- %JSARGS% "%TEST_FILTER%" >> "%LOG%" 2>&1
) else if defined JSARGS (
  call %PM% test -- %JSARGS% >> "%LOG%" 2>&1
) else (
  call %PM% test >> "%LOG%" 2>&1
)
if errorlevel 1 set "RC=1"
goto :report

:report
if exist "tools\test\make-test-report.ps1" goto :do_report
echo [run-tests] tools\test\make-test-report.ps1 not found. See %LOG%
goto :end

:do_report
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\test\make-test-report.ps1" -OutDir "%OUT%" -Stack %STACK% -Mode %MODE% -ExitCode %RC%
if errorlevel 3 if "%RC%"=="0" set "RC=3"
goto :end

rem --- errors
:bad_mode
echo [run-tests] invalid mode: %MODE% (use unit, db, e2e, check or all)
set "RC=2"
goto :end

:no_stack
echo [run-tests] no *.sln or package.json in the project root.
set "RC=2"
goto :end

:many_sln
echo [run-tests] several .sln found. Set TEST_TARGET to the .sln or .csproj to test.
set "RC=2"
goto :end

:no_settings
echo [run-tests] runsettings not found: %SETTINGS%
set "RC=2"
goto :end

:many_rs
echo [run-tests] several *.runsettings found. Pass one as the 2nd argument.
set "RC=2"
goto :end

:unsupported
echo [run-tests] mode %MODE% is not supported for a plain JS project.
set "RC=3"
goto :end

:not_installed
echo [run-tests] no "test" script in package.json (tests not installed).
set "RC=3"
goto :end

:nothing_ran
echo [run-tests] none of the test scripts for mode %MODE% exist in package.json (tests not installed).
rmdir /s /q "%OUT%" 2>nul
set "RC=3"
goto :end

:end
popd
exit /b %RC%

rem --- subroutines (reached only by call)
:count_rs
set /a RS_COUNT+=1
set "SETTINGS=%~1"
exit /b 0

:check_step
powershell -NoProfile -Command "try { $p = Get-Content -Raw -Encoding UTF8 package.json | ConvertFrom-Json } catch { exit 1 }; if ($p.scripts.'%~1') { exit 0 } else { exit 1 }"
if errorlevel 1 (
  echo [run-tests] skip: no %~1 script in package.json
  >> "%OUT%\summary.txt" echo %~1: skipped
  exit /b 0
)
set /a RAN+=1
echo [run-tests] %PM% run %~1
call %PM% run %~1 >> "%LOG%" 2>&1
if errorlevel 1 (
  set "RC=1"
  >> "%OUT%\summary.txt" echo %~1: failed
) else (
  >> "%OUT%\summary.txt" echo %~1: passed
)
exit /b 0

:vue_step
findstr /c:"\"%~1\"" package.json >nul 2>&1
if errorlevel 1 (
  echo [run-tests] skip: no %~1 script in package.json
  exit /b 0
)
set /a RAN+=1
echo [run-tests] pnpm %~1
if /i "%~2"=="e2e" goto :vue_step_e2e
set "EXTRA="
set "ONLY="
if defined TEST_FILTER set ONLY="%TEST_FILTER%"
if "%~3"=="1" set EXTRA=--coverage.enabled=true --coverage.reporter=clover --coverage.reportsDirectory="%OUT%\coverage"
call pnpm %~1 %ONLY% --reporter=default --reporter=junit --outputFile.junit="%RAW%\%~2.junit.xml" %EXTRA% >> "%LOG%" 2>&1
goto :vue_step_done
:vue_step_e2e
set "PLAYWRIGHT_JUNIT_OUTPUT_FILE=%RAW%\e2e.junit.xml"
if defined TEST_FILTER (
  call pnpm %~1 "%TEST_FILTER%" --reporter=junit >> "%LOG%" 2>&1
  goto :vue_step_done
)
call pnpm %~1 --reporter=junit >> "%LOG%" 2>&1
:vue_step_done
if errorlevel 1 set "RC=1"
exit /b 0
