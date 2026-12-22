# knowledge-base

Двухцелевой репозиторий: шаблон Python-бэкенда для e-commerce и личная база учебных конспектов на русском. Канонический источник правил — `AGENTS.md`. При конфликте указаний: пользователь → `AGENTS.md` → конфиг и код → конвенции репозитория → документация и заметки → общие практики.

## 1. Текущее состояние

- `main.py` пуст, пакетной архитектуры приложения нет — не придумывай слои и структуру без задачи.
- `tests/test_example.py` пуст: `.venv/bin/pytest` сейчас возвращает код 5 (`no tests collected`) — это ожидаемо.
- `notes/` — рабочие конспекты; `tmp/` gitignored (черновики и примеры, включая `tmp/notes-example/`) — правки там не коммитятся.
- `Dockerfile` отсутствует; `.dockerignore` уже настроен (исключает `.agents/`, `.claude/`, `.gigacode/`, `notes/`, `AGENTS.md`).
- `README.md` — гайд по первичной настройке macOS, а не документация приложения.

## 2. Структура

```text
knowledge-base/
├── AGENTS.md                  # канонические инструкции для агентов
├── README.md                  # первичная настройка macOS (Homebrew, zsh, SSH, Python, venv)
├── main.py                    # пустая точка входа; пакетной архитектуры пока нет
├── conftest.py                # load_dotenv, логирование pytest, Playwright-контекст
├── pytest.ini                 # testpaths=tests, pythonpath=., strict-markers
├── requirements.in            # прямые зависимости (источник истины)
├── requirements.txt           # pinned-лок (pip freeze)
├── .env                       # секреты проекта (gitignored)
├── .editorconfig
├── .gitignore
├── .dockerignore
├── .vscode/
│   ├── extensions.json
│   ├── settings.json
│   └── snippets.code-snippets
├── .agents/
│   └── skills/                # канонические Agent Skills (см. §7)
│       ├── api-notion/SKILL.md
│       ├── api-stepik/SKILL.md
│       ├── code-review/
│       │   ├── SKILL.md
│       │   └── references/
│       │       ├── prism.md
│       │       ├── reporting.md
│       │       └── scanners.md
│       ├── create-notes/SKILL.md
│       ├── create-skills/SKILL.md
│       ├── finalize-changes/SKILL.md
│       ├── sync-agents-junctions/
│       │   ├── SKILL.md
│       │   └── scripts/
│       │       ├── create-junctions.cmd
│       │       └── create-junctions.ps1
│       └── sync-agents-symlinks/
│           ├── SKILL.md
│           └── scripts/create-symlink.sh
├── notes/
│   ├── Дорожная карта/
│   │   ├── Изучение основ.md
│   │   └── Повышение уровня.md
│   ├── Конспект AI-Driven PDLC/
│   │   ├── Конспект.md
│   │   └── Изображения/
│   ├── Конспект Объектно-ориентированное программирование/
│   │   ├── Конспект.md
│   │   └── Изображения/
│   │       └── img-01.png
│   └── Конспект Основы программирование на Python/
│       ├── Конспект.md
│       └── Изображения/
├── tests/
│   └── test_example.py        # пустой — pytest возвращает exit code 5
└── tmp/                       # gitignored черновики и примеры
    ├── base_summary.py
    ├── example.py
    ├── func_summary.py
    ├── roadmap.py
    └── notes-example/
        ├── basic_ai_notes/
        └── advanced_ai_notes/
```

- При добавлении, удалении или переименовании файлов обновляй дерево в той же задаче. `.venv/`, `.git/`, `__pycache__/`, кеши Ruff/pytest и `.DS_Store` в дерево не включай.
- Зеркала `.claude/`, `.gemini/`, `.gigacode/` и файлы `CLAUDE.md`, `GEMINI.md`, `GIGACODE.md` — производные (§8); в рабочем дереве могут отсутствовать до синхронизации.

## 3. Окружение и зависимости

- Python 3.14.11 в `.venv`; системный Python инструментов проекта не содержит. Запускай команды из корня через `.venv/bin/python`, `.venv/bin/pytest`, `.venv/bin/ruff` или активируй `.venv`.
- `pyproject.toml` и `ruff.toml` нет: pytest настроен в `pytest.ini`, Ruff работает с дефолтными правилами и line length 88.
- `requirements.in` — прямые зависимости (источник истины), `requirements.txt` — pinned-лок (`pip freeze`). Стек: FastAPI, Pydantic, SQLAlchemy, psycopg, pika, pytest + Playwright/Allure/Faker/httpx/requests/xdist, Ruff, python-dotenv, openpyxl, python-slugify, а для ревью — Bandit, pip-audit и Semgrep.
- Цикл обновления окружения (только с явного согласия по §9):

```bash
.venv/bin/python -m pip install -r requirements.txt
.venv/bin/python -m pip install --upgrade -r requirements.in
.venv/bin/python -m pip freeze > requirements.txt
```

- Не добавляй и не обновляй зависимости, не правь `requirements.in` и `requirements.txt` без явного согласия.

## 4. Тестирование

- Новые тесты — в `tests/`. Один файл: `.venv/bin/pytest tests/test_x.py`; фильтр: `-k "name"`; параллельно: `-n auto`.
- `pytest.ini` включает `--strict-markers`: незарегистрированный маркер ломает сбор. Сейчас зарегистрирован только `example_marker` — новые маркеры добавляй в `pytest.ini`.
- `conftest.py` при импорте вызывает `load_dotenv()`; autouse-фикстура логирует начало и конец каждого теста (CLI-логирование `INFO` включено); `browser_context_args` задаёт `ru-RU`, `Europe/Moscow`, viewport `1440×900`, явные параметры (например, `--device`) имеют приоритет.
- Playwright: `.venv/bin/pytest --headed`, `--browser=firefox|webkit` (по умолчанию chromium); скриншоты и tracing сохраняются только при падении (`--screenshot only-on-failure`, `--tracing retain-on-failure`). Не дублируй настройку контекста в тестах.
- API-тесты — через `httpx` или `requests`; E2E — Playwright через `pytest-playwright`; тестовые данные — через Faker, где уместно. Не ослабляй проверки ради прохождения тестов.

## 5. Линтинг, форматирование и стиль

- Базовые команды: `.venv/bin/ruff check .`; при необходимости `.venv/bin/ruff format .`, затем снова `.venv/bin/ruff check .`. `ruff check` файлы не изменяет и разрешён без подтверждения.
- Для точечных правок передавай явные пути: `.venv/bin/ruff check -- <файлы>`, `.venv/bin/ruff format -- <файлы>`. Не форматируй чужие файлы, `tmp/` и примеры кода в `notes/`.
- `.editorconfig`: Python — 4 пробела и 88 символов; JS/JSON/YAML/HTML/CSS/TOML/Markdown/sh — 2 пробела; Windows-скрипты — CRLF. VS Code настроен на Ruff-форматтер и Pylance `basic`.
- `# noqa` и аналогичные подавления для обхода линтера запрещены. Исправляй только ошибки, внесённые твоей правкой; ранее существовавшие перечисляй отдельно.
- Аннотации типов обязательны; docstrings — Google-style (`Args:`, `Returns:`/`Yields:`, `Raises:` по необходимости); пример — `conftest.py`.

## 6. База знаний (`notes/`)

- Язык материалов — русский. Для создания и переработки конспектов используй скилл `create-notes`.
- Notion — источник истины для материалов, которые там ведутся; локальный Markdown — экспорт или рабочая копия. Не считай его актуальным без проверки, не синхронизируй, не перезаписывай и не удаляй без явного согласия; не пиши в Notion без подтверждения.
- Факты, определения, числа, версии, примеры и ссылки сверяй с первоисточниками; неподтверждённое явно помечай.
- Сохраняй структуру, терминологию и стиль существующих конспектов; улучшай существующий материал вместо создания дубля; не переписывай темы вне задачи.

## 7. Agent Skills

Навыки лежат в `.agents/skills/<id>/SKILL.md`; поле `name` во frontmatter должно совпадать с id каталога. Перед специализированной работой загружай соответствующий `SKILL.md`. Новые навыки создавай в `.agents/skills/` (не в зеркалах); не создавай и не меняй `SKILL.md` без явного согласия (§9). Не дублируй процедуры навыков в этом файле.

| Skill | Назначение и ключевые ограничения |
|---|---|
| `api-notion` | Notion REST API: поиск, чтение, создание и изменение страниц, блоков, баз. Любая запись — только после явного подтверждения (§9). |
| `api-stepik` | Только чтение курсов, модулей, уроков и шагов Stepik. Единственный допустимый POST — OAuth-обмен токеном. `STEPIK_ACCESS_TOKEN` в `.env` обновляй только по явной просьбе или подтверждению. |
| `code-review` | Четырёхэтапное глубокое ревью: Ruff, pip-audit, Semgrep и Bandit; PRISM Standard из шести независимых ревьюеров; четыре слепых прохода (логика, безопасность, граничные случаи, регрессии); общий синтез. |
| `create-notes` | Создание и переработка учебных конспектов. |
| `create-skills` | Авторство и улучшение Agent Skills; `SKILL.md` по умолчанию переносимый. |
| `finalize-changes` | Подготовка незакоммиченных изменений к коммиту: docstrings, Ruff, опциональное ревью, архив, зеркала, коммит после отдельного подтверждения. Вызывай ТОЛЬКО если всё сообщение пользователя — ровно `Коммит`, `коммит`, `Готово` или `готово` (допускается один завершающий ASCII-пробел). |
| `sync-agents-symlinks` | Синхронизация зеркал агентов на macOS/Linux. |
| `sync-agents-junctions` | Синхронизация зеркал агентов на Windows. |

## 8. Зеркала агентов

- `.claude/`, `.gemini/`, `.gigacode/` и файлы `CLAUDE.md`, `GEMINI.md`, `GIGACODE.md` — производные зеркала `.agents/` и `AGENTS.md`, а не самостоятельный источник правил. В рабочем дереве их может не быть (например, после клонирования); восстановление — через helper-скиллы ниже.
- Никогда не редактируй через зеркала: запись по symlink или junction меняет канонический файл в `.agents/` или `AGENTS.md`.
- macOS/Linux:

```bash
sh .agents/skills/sync-agents-symlinks/scripts/create-symlink.sh -Verify  # проверка
sh .agents/skills/sync-agents-symlinks/scripts/create-symlink.sh         # применение, требует согласия (§9)
```

- Windows:

```cmd
.agents\skills\sync-agents-junctions\scripts\create-junctions.cmd -Verify
.agents\skills\sync-agents-junctions\scripts\create-junctions.cmd
```

- POSIX-скрипт создаёт для каждого элемента верхнего уровня `.agents/` относительный symlink в каждом каталоге агента (например, `.claude/skills -> ../.agents/skills`) и symlink-файлы инструкций на `AGENTS.md`. Windows-скрипт создаёт junction для каталогов и файлы-обёртки с одной строкой `@AGENTS.md` для инструкций. Коды `-Verify`: 0 — синхронизировано, 1 — есть pending, 2 — конфликт (ничего не изменено), 3 — ошибка запуска или ОС.
- Не создавай и не заменяй ссылки вручную; при `[PENDING]` или `[CONFLICT]` покажи вывод и следуй процедуре helper-скилла.

## 9. Безопасность и подтверждение изменений

- Все существующие файлы и данные считай пользовательскими. Любая операция, меняющая состояние репозитория или внешних систем, требует предварительного явного подтверждения: создание, изменение, удаление и перемещение файлов, конфигурации, зависимостей, Git-индекса и истории, запись в Notion или Stepik.
- Перед такой операцией покажи конкретный план: что и где меняется, какие есть риски; получи согласие и выполняй только согласованный объём. Явный запрос изменить конкретный файл — согласие только на этот файл и описанный объём; дополнительные изменения требуют отдельного согласия.
- Просьба изучить, проанализировать, найти ошибку, предложить решение или объяснить — не согласие на правки. Если просят исправить или обновить, сначала подготовь план и запроси подтверждение.
- Чтение, поиск, просмотр файлов и `ruff check` разрешены без подтверждения.
- `.env` в корне (gitignored) содержит `NOTION_TOKEN`, `STEPIK_CLIENT_ID`, `STEPIK_CLIENT_SECRET`, `STEPIK_ACCESS_TOKEN`. Никогда не выводи и не коммить их значения, не перезаписывай `.env` и пользовательскую конфигурацию без явного запроса. Обновление `STEPIK_ACCESS_TOKEN` — только по правилам `api-stepik` и явному подтверждению; запись в Notion — только с явным подтверждением.
- Если секрет попал в diff, предупреди, не воспроизводи значение и исключи файл из staging/commit.

## 10. Git и коммиты

- Формат: Conventional Commits `<type>[(scope)][!]: <subject>`. Заголовок — английский императив, ≤72 символов, без точки в конце; тело при необходимости — через пустую строку; несовместимые изменения — `!` и/или `BREAKING CHANGE:`. Типы: `feat`, `fix`, `chore`, `refactor`, `test`, `docs`, `style`.
- Перед коммитом проверь `git status`, `git diff`, `git diff --staged`; покажи предложенное сообщение и точные команды `git add` / `git commit`; запроси явное подтверждение. Прямая просьба выполнить коммит считается согласием, но сообщение и команду покажи и тогда.
- Индексируй только релевантные файлы; не используй `git add -A` при посторонних изменениях и зеркалах; никогда не индексируй содержимое через symlink или junction; проверь diff на секреты (§9). Несвязанные изменения — отдельные логические коммиты.
- Без отдельной явной просьбы запрещены: `git push`, `git commit --amend`, force push, переписывание истории, деструктивные сбросы, `--no-verify` и обход hooks. Разрешение на коммит не даёт разрешения на push.
- Полный маршрут подготовки к коммиту — скилл `finalize-changes` (триггер — точные сообщения из §7).
