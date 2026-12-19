---
name: create-skill
description: Создание и настройка skills для GigaCode CLI и Qwen Code. Использовать, когда нужно создать новый skill, привести существующий в соответствие с документацией, или добавить frontmatter.
priority: 10
---

# Create Skill

Создание и настройка skills для GigaCode CLI и Qwen Code (скиллы в `.agents/skills/` видят оба CLI через junctions).

## Структура skill

Каждый skill — это директория с обязательным файлом `SKILL.md`:

```
my-skill/
├── SKILL.md           # Основные инструкции (обязательно)
├── reference.md       # Дополнительные материалы (опционально)
├── scripts/           # Вспомогательные скрипты (опционально)
└── templates/         # Шаблоны артефактов (опционально)
```

Скрипты вызывай через интерпретатор (`python scripts/helper.py`, `node scripts/tool.js`), а не по голому пути — в некоторых окружениях сбрасывается executable-бит.

## Где создавать

| Тип | Путь |
|---|---|
| Project skill (для команды) | `.agents/skills/<skill-name>/SKILL.md` — источник истины; зеркала `.gigacode/skills/` и `.qwen/skills/` — junctions, видят скилл автоматически |
| Personal skill (только для себя) | GigaCode: `~/.gigacode/skills/<skill-name>/SKILL.md`; Qwen: `~/.qwen/skills/`, `~/.agents/skills/` или каталог из `skills.directories` |

## Структура SKILL.md

Файл состоит из YAML frontmatter и Markdown-инструкций:

```markdown
---
name: pdf-helper
description: Extract text and tables from PDF files. Use when working with PDFs or document extraction.
priority: 10
---

# PDF Helper

## Instructions

...
```

### Поля frontmatter

| Поле | Обязательность | Описание |
|---|---|---|
| `name` | Да | Имя skill. Допустимы unicode-буквы, цифры, `_`, `:`, `.`, `-`. Запрещены пробелы, слеши, скобки |
| `description` | Да | Что делает skill и когда его использовать. До 1024 символов |
| `priority` | Нет | Только порядок отображения в `/skills` (на срабатывание не влияет). Больше = выше; отрицательные — ниже. По умолчанию `0` |
| `paths` | Нет | Glob-паттерны для ограничения активации (`src/**/*.tsx`) |
| `user-invocable` | Нет | `false` — скрыть из `/<skill-name>` и `/skills`, оставить модели |
| `disable-model-invocation` | Нет | `true` — скрыть от модели, оставить ручной вызов |

Открытый стандарт agentskills.io добавляет опциональные `license`, `compatibility`, `metadata`, `allowed-tools` (experimental — поддержка зависит от агента).

### Правила для name

Подходит под regex: `/^[\p{L}\p{N}_:.-]+$/u`

**Разрешено:** буквы (включая unicode), цифры, `_`, `:`, `.`, `-`
**Запрещено:** пробелы, слеши, квадратные скобки

**Рекомендация:** использовать lowercase ASCII и дефисы (`my-skill-name`); до 64 символов, без ведущего, конечного и двойного дефиса (стандарт agentskills.io).
**Важно:** имя папки должно совпадать с `name` в frontmatter.

### Правила для description

Должен быть:

- непустой строкой;
- конкретным: описывать **что делает** и **когда использовать**;
- с явными триггерами для модели.

**Плохо:** `Helps with documents`
**Хорошо:** `Extract text and tables from PDF files, fill forms, merge documents. Use when working with PDFs, forms, or document extraction.`

### Пример с paths

```markdown
---
name: tsx-helper
description: React TSX component helper
paths:
  - 'src/**/*.tsx'
---
```

### Комбинация полей видимости

```markdown
---
name: hidden-helper
description: Hidden from normal model and user flows
user-invocable: false
disable-model-invocation: true
---
```

## Обновление skill

Отредактировать `SKILL.md` напрямую:

```bash
code .agents/skills/<skill-name>/SKILL.md
```

Изменения применяются при следующем запуске GigaCode CLI. Если CLI уже открыт — его нужно перезапустить. Qwen Code в обычной сессии следит за personal- и project-директориями скиллов: добавление, правка или удаление скилла обновляют его список и invocation state автоматически после короткой задержки — новая сессия не нужна. Рестарт требуется только в Bare mode (watchers там не стартуют).

## Удаление skill

```bash
rm -rf .agents/skills/<skill-name>
git commit -m "chore: remove unused skill <skill-name>"
```

## Проверка и отладка

После создания проверь:

1. **Description** — конкретный, с явными триггерами?
2. **Путь** — `.agents/skills/<skill-name>/SKILL.md` (не `skills/<skill-name>.md`); `name` совпадает с именем папки.
3. **YAML** — открывающий и закрывающий `---`, нет табов; ошибки видны через `cat SKILL.md | head -n 15`.
4. **Кодировка** — UTF-8, LF.
5. **Загрузка** — если скилл не срабатывает: `gigacode --debug` или `qwen --debug` покажут ошибки; затем сделать `description` конкретнее.
