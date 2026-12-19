@echo off
setlocal
rem Пересоздаёт локальные ссылки на .agents/ (источник истины): junction-зеркала .gigacode/ и .qwen/
rem по фактическому содержимому .agents/ и жёсткие ссылки GIGACODE.md / QWEN.md на AGENTS.md.
rem Git не хранит ссылки: после клонирования репозитория их нет - запустите этот скрипт.
rem Запуск: cmd (прав администратора не требует). Идемпотентен - можно запускать повторно.

set "ROOT=%~dp0..\..\.."
for %%I in ("%ROOT%") do set "ROOT=%%~fI"
set "AGENTS=%ROOT%\.agents"
set "FAILED="

if not exist "%AGENTS%\" (
    echo [create-junctions] .agents not found: run the script from the repository checkout 1>&2
    exit /b 1
)
if not exist "%ROOT%\AGENTS.md" (
    echo [create-junctions] AGENTS.md not found: run the script from the repository checkout 1>&2
    exit /b 1
)

if not exist "%ROOT%\.gigacode" mkdir "%ROOT%\.gigacode"
if not exist "%ROOT%\.qwen" mkdir "%ROOT%\.qwen"

rem Зеркала создаются по фактическому содержимому .agents/ - по одному junction на каталог.
for /d %%D in ("%AGENTS%\*") do (
    call :mirror ".gigacode\%%~nxD" || set "FAILED=1"
    call :mirror ".qwen\%%~nxD" || set "FAILED=1"
)

call :filelink "GIGACODE.md" || set "FAILED=1"
call :filelink "QWEN.md" || set "FAILED=1"

if defined FAILED (
    echo [create-junctions] FAILED: some links were not created, see messages above 1>&2
    exit /b 1
)
echo [create-junctions] OK: junctions point to %AGENTS%, GIGACODE.md and QWEN.md hard-linked to AGENTS.md
exit /b 0

:mirror
set "LINK=%ROOT%\%~1"
set "TARGET=%AGENTS%\%~nx1"
if exist "%LINK%\" rmdir "%LINK%" 2>nul
if exist "%LINK%\" (
    rem Непустой каталог зеркала (уникальные файлы) не удаляется - нужна ручная зачистка.
    echo [create-junctions] cannot remove non-empty %LINK% 1>&2
    exit /b 1
)
mklink /J "%LINK%" "%TARGET%" >nul 2>&1
if errorlevel 1 (
    echo [create-junctions] mklink failed for %LINK% 1>&2
    exit /b 1
)
exit /b 0

:filelink
rem Жёсткая ссылка файла (GIGACODE.md / QWEN.md) на AGENTS.md - источник правды.
rem Локальные правки ссылочного файла при пересоздании теряются: правки вносить только в AGENTS.md.
set "LINK=%ROOT%\%~1"
set "TARGET=%ROOT%\AGENTS.md"
if exist "%LINK%" del "%LINK%" 2>nul
if exist "%LINK%" (
    echo [create-junctions] cannot remove %LINK% 1>&2
    exit /b 1
)
mklink /H "%LINK%" "%TARGET%" >nul 2>&1
if errorlevel 1 (
    echo [create-junctions] mklink /H failed for %LINK% 1>&2
    exit /b 1
)
exit /b 0
