---
name: sync-agents-junctions
description: >
  Создаёт, восстанавливает и проверяет локальные Windows-ссылки для Claude, Gemini
  и GigaCode: junction-каталоги в .claude/, .gemini/, .gigacode/ по каноническому
  содержимому .agents/ и файлы CLAUDE.md, GEMINI.md, GIGACODE.md с импортом
  @AGENTS.md. Используй после клонирования или переноса репозитория на Windows,
  когда нужные junction или файлы инструкций отсутствуют, устарели, указывают не
  туда либо требуется проверить их состояние.
compatibility: >
  Windows 10/11 или Windows Server с локальным диском NTFS; Windows PowerShell 5.1+
  (в PowerShell 7 используй pwsh); cmd — через .cmd-обёртку. Сетевые диски и
  UNC-пути не поддерживаются. Права администратора не нужны.
---

# Синхронизация junction-ссылок агентов

## Область

- Только Windows. Скрипт на другой ОС завершается с кодом 3; на macOS и Linux используй скилл `create-symlink`.
- Источник истины для инструкций — `AGENTS.md`, для каталогов агентов — `.agents/`.
- Каждый каталог верхнего уровня `.agents/` (`skills`, `rules` и любые другие) получает junction в `.claude/`, `.gemini/` и `.gigacode/`.
- Junction работает только с каталогами. Файл верхнего уровня в `.agents/` считается неподдерживаемым и приводит к ошибке до изменений; на POSIX такие файлы связываются обычным symlink.

| Путь | Тип | Цель или содержимое |
|---|---|---|
| `.claude\<name>`, `.gemini\<name>`, `.gigacode\<name>` | junction | `<корень>\.agents\<name>` |
| `CLAUDE.md`, `GEMINI.md`, `GIGACODE.md` | обычный UTF-8-файл без BOM | одна строка `@AGENTS.md` |

Junction хранит абсолютный путь к цели. После переноса или копирования репозитория запусти скрипт заново: битый junction на ожидаемом месте будет пересоздан, если его цель после нормализации заканчивается на `\.agents\<name>`. Любая другая внешняя ссылка даёт конфликт.

Общий контракт с `create-symlink` одинаков: проверка без записи, конфликты до изменений, сохранение корректных ссылок, очистка только управляемых устаревших ссылок и повторная проверка после применения. Различия ниже вызваны возможностями ОС.

## Поведение

- Скрипт сам определяет корень репозитория по своему расположению; запуск из другого текущего каталога допустим.
- Скрипт требует локальный NTFS-диск. UNC-путь и подключённый сетевой диск отклоняются до любых изменений с содержательной ошибкой.
- Недостающие `.claude/`, `.gemini/`, `.gigacode/` создаются как обычные каталоги. Симлинк (включая висячий) или файл на их месте — конфликт.
- Корректный junction на ожидаемом месте сохраняется: его не удаляют и не создают заново. Отсутствующий создаётся.
- Неверный junction или symlink на ожидаемом месте заменяется, если его цель после нормализации ведёт внутрь текущего `.agents/` либо заканчивается на `\.agents\<name>` (старый абсолютный путь после переноса репозитория). Промежуточные каталоги цели разрешаются физически, последний элемент не разворачивается: сам элемент `.agents\<name>` может быть ссылкой. Ссылка на другой внешний путь — конфликт.
- Устаревшие ссылки (имя больше не соответствует каталогу `.agents/`) удаляются, если их цель после нормализации ведёт внутрь текущего `.agents/`. Чужие ссылки и обычные файлы и каталоги не трогаются, кроме распознанных Git-заглушек.
- `CLAUDE.md`, `GEMINI.md`, `GIGACODE.md`: отсутствующий файл создаётся; правильная обёртка `@AGENTS.md` сохраняется. Git-заглушка (`AGENTS.md`), любая ссылка (symlink или junction) и старый hardlink с содержимым `AGENTS.md` заменяются обёрткой. Обычный файл или hardlink с иным содержимым — конфликт.
- Git-заглушка — обычный файл, который Git выгрузил при `core.symlinks=false`: `..\.agents\<name>` для ссылки в каталоге агента (допускается `/`) или `AGENTS.md` для файла инструкций. Допускается ровно один завершающий LF или CRLF. Заглушка распознаётся и заменяется; устаревшие Git-заглушки удаляются.
- Служебные имена `.DS_Store`, `._*`, `.directory`, `Thumbs.db`, `ehthumbs.db`, `desktop.ini` не связываются и не изменяются.
- Скрипт не изменяет `.agents/` и `AGENTS.md`. Содержимое зеркал не редактируй: запись через junction меняет источник.
- Все конфликты собираются до первого изменения; при конфликте печатаются строки `[CONFLICT]`, в файловой системе ничего не меняется, код возврата 2.
- Элементы, которые нужно удалить, с атрибутом `ReadOnly` считаются конфликтом до изменений. Права ACL заранее не проверяются.
- Транзакционного отката нет: при ошибке прав или файловой системы во время применения может остаться частичное состояние. Повтори `-Verify`, устрани причину и запусти синхронизацию снова.
- Удаление junction и symlink не рекурсивное: удаляется сама ссылка, а не её цель.
- Права администратора и режим разработчика Windows не нужны. `-ExecutionPolicy Bypass` действует только на запущенный процесс PowerShell и не меняет политику системы.

## Порядок работы

1. Запусти `-Verify`: он только читает состояние.
2. Покажи пользователю `[PENDING]`/`[CONFLICT]` и получи явное подтверждение изменений по `AGENTS.md` §9. При `[CONFLICT]` не применяй синхронизацию: сначала разбери конфликт вручную.
3. Только после подтверждения запусти скрипт без `-Verify`. Он применяет изменения и затем сам повторно проверяет результат.
4. После успешного применения повтори `-Verify`; код 0 подтверждает итоговое состояние.

## Команды

Команды ниже выполняются из каталога скилла; пути `scripts/` указаны относительно него. Из корня репозитория сначала перейди в каталог скилла. Скрипт сам находит корень репозитория. Обёртка `.cmd` вызывает встроенный Windows PowerShell и передаёт ей аргументы.

```cmd
cd .agents\skills\create-junctions

:: Проверка без записи
.\scripts\create-junctions.cmd -Verify

:: Применение после подтверждения
.\scripts\create-junctions.cmd

:: Повторная проверка
.\scripts\create-junctions.cmd -Verify
```

```powershell
Set-Location .agents\skills\create-junctions
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File .\scripts\create-junctions.ps1 -Verify
pwsh -NoLogo -NoProfile -ExecutionPolicy Bypass -File .\scripts\create-junctions.ps1 -Verify
```

В PowerShell 7 вместо `powershell.exe` можно указать `pwsh`. Для справки используй `-Help` (например, `.\scripts\create-junctions.cmd -Help`).

## Статусы и коды возврата

- `[OK] <путь> -> <цель> [junction]` — корректный junction; `[OK] <файл> -> @AGENTS.md [wrapper]` — корректная обёртка.
- `[PENDING] <действие>: <путь> ...` — что требуется изменить.
- `[CONFLICT] <причина>` — ручной конфликт; `[ERROR] <причина>` — ошибка запуска или выполнения.

| Код | Значение |
|---|---|
| 0 | синхронизировано или `-Verify` подтвердил полностью корректное состояние |
| 1 | `-Verify` нашёл отложенные изменения; файлы не изменялись |
| 2 | найден конфликт; при первичной проверке файлы не изменялись |
| 3 | неверный вызов, неподдерживаемая ОС или диск, ошибка выполнения или проваленная пост-проверка |

После синхронизации отдельно проверь GigaCode: по документации CLI читает и `GIGACODE.md`, и `AGENTS.md`, поэтому обёртка может дублировать инструкции. Сравни вывод `/memory`; если дублирование подтвердилось, отказ от `GIGACODE.md` — отдельное изменение контракта скилла, согласуй его с пользователем.

## Git на Windows

- Git не хранит junction. Git for Windows при `core.symlinks=false` выгружает отслеживаемый symlink как текстовый файл, который скрипт заменяет junction или обёрткой.
- Замена отслеживаемого symlink не является обычным typechange: Git видит удаление ссылки, а `git add -A` добавляет содержимое junction-зеркал как новые копии. Поэтому после синхронизации не индексируй зеркала и не используй `git add -A`; добавляй только явные правки `.agents/`, `AGENTS.md` и самого скилла.
- Для POSIX-состояния используй чистый checkout и `create-symlink`.

## Почему так

- Junction создаётся без прав администратора, но работает только с каталогами; для файлов инструкций выбран `@AGENTS.md`. Это импорт, а не копия правил; его поддерживают Claude Code, Gemini CLI и GigaCode CLI.
- `New-Item -ItemType Junction` в Windows PowerShell 5.1 и затронутых версиях PowerShell 7 ошибается, если цель содержит `[` или `]`: `-Target` трактует их как шаблон. Поэтому скрипт вызывает `mklink /J` с фиксированным шаблоном и передаёт пути через переменные окружения дочернего `cmd.exe`.
- Для удаления используется `[System.IO.Directory]::Delete(path, $false)` или `[System.IO.File]::Delete`, а не рекурсивное удаление: оно не обходит reparse point и не затрагивает цель ссылки.
- Для сравнения путей и проверки принадлежности к `.agents/` используются физические пути Windows API, а не только строковое сравнение: это учитывает 8.3-имена, volume GUID, `subst` и junction-компоненты. Для отсутствующих целей нормализуется существующая часть пути. Последний компонент пути не разворачивается, чтобы ссылка на элемент `.agents/<name>` считалась управляемой, даже если этот элемент сам является ссылкой.
- Обёртка `.cmd` отключает delayed expansion и очищает унаследованную переменную `ERRORLEVEL`, чтобы путь с `!` и код возврата PowerShell не искажались.

## Источники

- Microsoft Learn, `mklink`: https://learn.microsoft.com/windows-server/administration/windows-commands/mklink
- Microsoft Learn, Hard links and junctions: https://learn.microsoft.com/windows/win32/fileio/hard-links-and-junctions
- Microsoft Learn, `GetFinalPathNameByHandleW`: https://learn.microsoft.com/windows/win32/api/fileapi/nf-fileapi-getfinalpathnamebyhandlew
- Microsoft Learn, `New-Item` (PowerShell 5.1): https://learn.microsoft.com/powershell/module/microsoft.powershell.management/new-item?view=powershell-5.1
- Microsoft Learn, `Directory.Delete`: https://learn.microsoft.com/dotnet/api/system.io.directory.delete?view=netframework-4.8.1
- PowerShell, issue #6232: https://github.com/PowerShell/PowerShell/issues/6232
- Git for Windows, Symbolic links: https://gitforwindows.org/symbolic-links.html
- Git, `core.symlinks`: https://git-scm.com/docs/git-config#Documentation/git-config.txt-coresymlinks
- Claude Code, Memory: https://code.claude.com/docs/en/memory
- Gemini CLI, GEMINI.md и импорт: https://google-gemini.github.io/gemini-cli/docs/cli/gemini-md.html
- GigaCode CLI, Memory: https://gitverse.ru/docs/ai/ai-assistant-gigacode/gigacode-cli/memory
- Agent Skills: https://agentskills.io/specification.md и https://agentskills.io/skill-creation/best-practices.md
