---
name: create-symlink
description: >
  Создаёт и пересоздаёт симлинки для Claude, Gemini и GigaCode: каждый элемент
  .agents/ в .claude/, .gemini/, .gigacode/ и файлы CLAUDE.md, GEMINI.md,
  GIGACODE.md на AGENTS.md на macOS и Linux. Используй, когда содержимое
  .agents/ изменилось или ссылки агентов отсутствуют либо устарели.
---

# Синхронизация симлинков агентов

## Область

- Только macOS и Linux. Если `uname -s` вернул не `Darwin` и не `Linux`, скилл не выполняется: сообщи пользователю и остановись.
- Источник истины для файлов инструкций — `AGENTS.md`: `CLAUDE.md`, `GEMINI.md`, `GIGACODE.md` должны быть ссылками на него.
- Источник истины для каталогов агентов — `.agents/`: каждый элемент верхнего уровня (`skills`, `rules` и любые другие) получает ссылку в `.claude/`, `.gemini/`, `.gigacode/`.

| Ссылка | Цель |
|---|---|
| `CLAUDE.md`, `GEMINI.md`, `GIGACODE.md` | `AGENTS.md` |
| `.claude/<name>`, `.gemini/<name>`, `.gigacode/<name>` | `../.agents/<name>` |

## Поведение

- При каждом запуске ссылки на `.agents/` и файлы инструкций пересоздаются: скрипт удаляет все симлинки, ведущие в `.agents/` (включая устаревшие), и симлинки `CLAUDE.md`, `GEMINI.md`, `GIGACODE.md`, затем создаёт их заново по текущему состоянию; ссылки на элементы, удалённые из `.agents/`, не восстанавливаются.
- Удаляются только симлинки; обычные файлы и каталоги не трогай.
- Если на месте ссылки находится обычный файл или каталог, скрипт сообщает конфликт и завершается до любых изменений.
- Чужие симлинки, которые не ведут в `.agents/` и не совпадают по имени с текущими элементами `.agents/` или файлами инструкций, не трогай.
- Цели относительные (`AGENTS.md`, `../.agents/<name>`), поэтому ссылки переживают перенос репозитория.
- Служебные файлы ОС (например, `.DS_Store`, `Thumbs.db`) не связываются; полный список задаёт функция `is_ignored`.
- Запускай из корня репозитория. Если нет `.agents/` или `AGENTS.md`, скрипт завершается с ошибкой до изменений.
- Не изменяй содержимое `.agents/` и `AGENTS.md`.

## Команды

```sh
#!/bin/sh
set -eu

OS=$(uname -s)
case "$OS" in
  Darwin|Linux) ;;
  *) echo "ОШИБКА: поддерживаются только macOS и Linux; текущая ОС: $OS" >&2; exit 1 ;;
esac

ROOT=$(pwd -P)

# Служебные файлы ОС, которые не связываются
is_ignored() {
  case "$1" in
    .DS_Store|._*|.directory|Thumbs.db|ehthumbs.db|desktop.ini) return 0 ;;
  esac
  return 1
}

[ -d .agents ] || { echo "ОШИБКА: запусти из корня репозитория: нет .agents/" >&2; exit 1; }
[ -f AGENTS.md ] || { echo "ОШИБКА: нет AGENTS.md" >&2; exit 1; }

# 1. Проверить конфликты до любых изменений
for name in CLAUDE.md GEMINI.md GIGACODE.md; do
  if [ -e "$name" ] && [ ! -L "$name" ]; then
    echo "КОНФЛИКТ: $name существует и не является симлинком" >&2
    exit 1
  fi
done

for tool in .claude .gemini .gigacode; do
  if [ -e "$tool" ] && [ ! -d "$tool" ]; then
    echo "КОНФЛИКТ: $tool существует и не является каталогом" >&2
    exit 1
  fi
done

for src in .agents/* .agents/.[!.]* .agents/..?*; do
  [ -e "$src" ] || [ -L "$src" ] || continue
  name=${src##*/}
  if is_ignored "$name"; then continue; fi
  for tool in .claude .gemini .gigacode; do
    dst="$tool/$name"
    if [ -e "$dst" ] && [ ! -L "$dst" ]; then
      echo "КОНФЛИКТ: $dst существует и не является симлинком" >&2
      exit 1
    fi
  done
done

# 2. Удалить старые ссылки на .agents/
for tool in .claude .gemini .gigacode; do
  mkdir -p "$tool"
  for dst in "$tool"/* "$tool"/.[!.]* "$tool"/..?*; do
    if [ -L "$dst" ]; then
      case "$(readlink "$dst")" in
        ../.agents/*|.agents/*|"$ROOT"/.agents/*) rm "$dst" ;;
      esac
    fi
  done
done

# 3. Создать ссылки на текущее содержимое .agents/
for src in .agents/* .agents/.[!.]* .agents/..?*; do
  [ -e "$src" ] || [ -L "$src" ] || continue
  name=${src##*/}
  if is_ignored "$name"; then continue; fi
  for tool in .claude .gemini .gigacode; do
    dst="$tool/$name"
    if [ -L "$dst" ]; then
      rm "$dst"
    fi
    ln -s "../$src" "$dst"
  done
done

# 4. Пересоздать ссылки на AGENTS.md
for name in CLAUDE.md GEMINI.md GIGACODE.md; do
  if [ -L "$name" ]; then
    rm "$name"
  fi
  ln -s AGENTS.md "$name"
done
```

## Проверка

```sh
OS=$(uname -s)
case "$OS" in
  Darwin|Linux) ;;
  *) echo "ОШИБКА: поддерживаются только macOS и Linux; текущая ОС: $OS" >&2; exit 1 ;;
esac

[ -d .agents ] || { echo "ОШИБКА: нет .agents/" >&2; exit 1; }
fail=0

is_ignored() {
  case "$1" in
    .DS_Store|._*|.directory|Thumbs.db|ehthumbs.db|desktop.ini) return 0 ;;
  esac
  return 1
}

for name in CLAUDE.md GEMINI.md GIGACODE.md; do
  if [ -L "$name" ] && [ "$(readlink "$name")" = "AGENTS.md" ]; then
    printf '%s -> %s\n' "$name" "$(readlink "$name")"
  else
    echo "НЕ ОК: $name" >&2
    fail=1
  fi
done

for tool in .claude .gemini .gigacode; do
  for src in .agents/* .agents/.[!.]* .agents/..?*; do
    [ -e "$src" ] || [ -L "$src" ] || continue
    name=${src##*/}
    if is_ignored "$name"; then continue; fi
    dst="$tool/$name"
    if [ -L "$dst" ] && [ "$(readlink "$dst")" = "../.agents/$name" ]; then
      printf '%s -> %s\n' "$dst" "$(readlink "$dst")"
    else
      echo "НЕ ОК: $dst" >&2
      fail=1
    fi
  done
done

exit "$fail"
```

Ожидаемо: `CLAUDE.md`, `GEMINI.md`, `GIGACODE.md` ведут на `AGENTS.md`, а каждый элемент `.agents/` связан с каждым из трёх каталогов; строк `НЕ ОК` нет.

## Почему так

- POSIX `ln` не заменяет существующий путь без `-f`, а `-s` создаёт симлинк. Скрипт сам проверяет `-L` и удаляет только симлинк, поэтому не зависит от различий `-f`, `-n` и `-T` в GNU и BSD/macOS.
- `ln -sf` для ссылки на каталог опасен: GNU `ln` по умолчанию считает такую цель каталогом и создаёт ссылку внутри неё; поведение `-n`/`-T` различается между реализациями. Явное удаление старого симлинка и `ln -s` предсказуемее.
- Относительные цели — стандартная практика symlink farm (GNU Stow) и переносимость при перемещении репозитория (GNU Coreutils).
- Замена не атомарна: между `rm` и `ln` ссылка кратковременно отсутствует. Для локального репозитория это допустимо; для конкурентно читаемых ссылок создают новый симлинк и переименовывают его (см. Chris Siebenmann).
- Команды написаны на POSIX `sh` (`set -eu`, без `shopt`, массивов и `pipefail`), поэтому работают через `/bin/sh` в macOS и Linux, в том числе там, где нет Bash.

## Источники

- POSIX.1-2024, `ln`: https://pubs.opengroup.org/onlinepubs/9799919799/utilities/ln.html
- GNU Coreutils, `ln`: https://www.gnu.org/software/coreutils/manual/html_node/ln-invocation.html
- GNU Stow: https://www.gnu.org/software/stow/manual/stow.html
- Chris Siebenmann, «The TLS certificate multi-file problem»: https://utcc.utoronto.ca/~cks/space/blog/sysadmin/TLSCertificateMultifileProblem
