---
name: create-symlink
description: >
  Creates the repository symlinks that connect agent-specific paths to the
  canonical AGENTS.md and .agents/skills. Use when setting up a clone or
  template, when CLAUDE.md, GEMINI.md, GIGACODE.md, .claude/skills,
  .gemini/skills, or .gigacode/skills are missing or broken, or when several
  agents must share one set of rules and skills on macOS, Linux, or Windows.
---

# Создание симлинков

`AGENTS.md` и `.agents/skills/` — канонические источники. `CLAUDE.md`, `GEMINI.md`, `GIGACODE.md` и каталоги `skills` для этих агентов должны быть ссылками на них, а не копиями.

Инструменты, которые читают `AGENTS.md` напрямую, в отдельной ссылке не нуждаются: например, Qwen Code читает и `AGENTS.md`, и `.agents/skills`. Для Codex и Cursor поддержку `.agents/skills` проверяй по документации используемой версии.

## Что создать

| Путь | Тип | Цель |
|---|---|---|
| `CLAUDE.md` | ссылка на файл | `AGENTS.md` |
| `GEMINI.md` | ссылка на файл | `AGENTS.md` |
| `GIGACODE.md` | ссылка на файл | `AGENTS.md` |
| `.claude/skills` | ссылка на каталог | `../.agents/skills` |
| `.gemini/skills` | ссылка на каталог | `../.agents/skills` |
| `.gigacode/skills` | ссылка на каталог | `../.agents/skills` |

`.gemini/skills` — родной путь Gemini CLI, но он также читает `.agents/skills`; ссылка нужна только версиям без поддержки alias.

Цели указывай относительными: так ссылки не сломаются при переносе репозитория.

## macOS и Linux

Из корня репозитория:

```bash
mkdir -p .claude .gemini .gigacode

ln -s AGENTS.md CLAUDE.md
ln -s AGENTS.md GEMINI.md
ln -s AGENTS.md GIGACODE.md

ln -s ../.agents/skills .claude/skills
ln -s ../.agents/skills .gemini/skills
ln -s ../.agents/skills .gigacode/skills
```

## Windows

Симлинки на файлы требуют прав администратора или включённого режима разработчика. Junction для каталогов создаётся без этих прав:

```cmd
mklink CLAUDE.md AGENTS.md
mklink GEMINI.md AGENTS.md
mklink GIGACODE.md AGENTS.md
mklink /J .claude\skills .agents\skills
mklink /J .gemini\skills .agents\skills
mklink /J .gigacode\skills .agents\skills
```

PowerShell:

```powershell
New-Item -ItemType SymbolicLink -Path CLAUDE.md -Target AGENTS.md
New-Item -ItemType SymbolicLink -Path GEMINI.md -Target AGENTS.md
New-Item -ItemType SymbolicLink -Path GIGACODE.md -Target AGENTS.md
New-Item -ItemType Junction -Path .claude\skills -Target .agents\skills
New-Item -ItemType Junction -Path .gemini\skills -Target .agents\skills
New-Item -ItemType Junction -Path .gigacode\skills -Target .agents\skills
```

Если симлинки на файлы недоступны, а инструмент поддерживает импорт `@AGENTS.md`, замени файл инструкций файлом с единственной строкой:

```text
@AGENTS.md
```

Для каталогов `@`-импорт не работает — только junction или копия.

## Проверка

Сначала проверь, не заняты ли пути чем-то, кроме ссылок:

```bash
paths="CLAUDE.md GEMINI.md GIGACODE.md .claude/skills .gemini/skills .gigacode/skills"

for p in $paths; do
  [ -e "$p" ] && [ ! -L "$p" ] && echo "occupied: $p"
done

for p in $paths; do
  [ -L "$p" ] || { echo "not a link: $p"; continue; }
  printf '%-22s -> %s\n' "$p" "$(readlink "$p")"
done

realpath .claude/skills .gemini/skills .gigacode/skills
```

Ожидаемо: файлы ведут на `AGENTS.md`, каталоги — на `../.agents/skills`, а `realpath` всех трёх каталогов совпадает с `.agents/skills`. Строка `occupied:` означает, что путь занят обычным файлом или каталогом и требует проверки; `not a link:` — что ссылка не создана. Настоящая ссылка в `ls -la` начинается с `l`.

## Ограничения

- Не перезаписывай существующий файл: сначала проверь, что это не пользовательские данные, и только потом заменяй.
- Не копируй содержимое `AGENTS.md` в файлы агентов — копии расходятся.
- Не создавай отдельные копии навыков: правки идут в `.agents/skills/`.
- Не создавай ссылки, дублирующие канон: Qwen Code читает `AGENTS.md` и `.agents/skills`, поэтому `QWEN.md → AGENTS.md` и `.qwen/skills → .agents/skills` загрузят одни и те же инструкции дважды.
- Если после клонирования на Windows ссылки стали обычными файлами с текстом пути, включи `git config core.symlinks true` и пересоздай ссылки либо используй `@AGENTS.md` и junction.
