# Сканеры этапа 1

Этап выполняет лид обычными командами, без субагентов. Цель — получить
воспроизводимые находки Ruff, pip-audit, Semgrep и Bandit, не меняя код.
Правила находок, этапов и сводок — в [reporting.md](reporting.md).

## Содержание

- [Общие требования](#общие-требования)
- [Ruff](#ruff)
- [pip-audit](#pip-audit)
- [Semgrep](#semgrep)
- [Bandit](#bandit)
- [Что нормализовать](#что-нормализовать)
- [Сбои и пропуски](#сбои-и-пропуски)

## Общие требования

- Запускай из корня репозитория команды из `.venv/bin/`, без установки пакетов
  и без `--fix` / `--unsafe-fixes`.
- Задай `PYTHONDONTWRITEBYTECODE=1`, чтобы Python-инструменты не создавали
  `__pycache__` во время ревью.
- Передавай явные пути из `scope.json` отдельными аргументами; не подставляй
  имена файлов в команду через неэкранированную строку.
- Сырой stdout и stderr пиши раздельно в `stage-1/raw/`. Не сливай stderr в
  JSON-файл и не выводи JSON целиком в чат: разбирай его и печатай выжимку.
- Сохраняй команду, версии инструментов, время, код возврата и путь к сырому
  файлу в `run.json`. Удобно получить версии без запуска CLI-обёрток Semgrep:
  `.venv/bin/python -c "from importlib.metadata import version; print(version('semgrep'))"`.
- Для каждого инструмента различай три исхода: успешно разобран (`done`),
  ожидаемо не применим (`skipped`) и сбой или неполный результат (`failed` /
  `incomplete`). Код возврата 1 при наличии находок — не сбой, но JSON всё
  равно должен разбираться.

Создай каталоги прогона перед командами:

```bash
RUN="tmp/reviews/<run-id>"
mkdir -p "$RUN/stage-1/raw" "$RUN/.tools/config" "$RUN/.tools/cache"
export PYTHONDONTWRITEBYTECODE=1
```

`<python-files>` ниже — массив путей к затронутым `.py`-файлам из области,
`<targets>` — массив текстовых файлов поддерживаемых языков в области.

## Ruff

Запускай для затронутых `.py`. Если их нет — `skipped`, причина «нет Python в
области».

```bash
.venv/bin/ruff check --output-format json -- "${PY_FILES[@]}" \
  > "$RUN/stage-1/raw/ruff-check.json" 2> "$RUN/stage-1/raw/ruff-check.err"
echo "$?" > "$RUN/stage-1/raw/ruff-check.exit"

.venv/bin/ruff format --check -- "${PY_FILES[@]}" \
  > "$RUN/stage-1/raw/ruff-format.txt" 2> "$RUN/stage-1/raw/ruff-format.err"
echo "$?" > "$RUN/stage-1/raw/ruff-format.exit"
```

- `ruff check` с JSON: 0 — чисто, 1 — есть нарушения; другое — ошибка запуска.
- `ruff format --check` с `--diff` не используй: выводится текст о
  форматировании; код 1 ожидаем при расхождениях. Это низкоприоритетные
  находки, если формат затрагивает изменение.
- Не запускай форматтер без `--check`, не добавляй `--fix`.

## pip-audit

Запускай, если `requirements.txt` существует и полностью закреплён точными
версиями. Уязвимость пакета относится ко всему lock-файлу, а не только к diff:
позже отметь `origin` как `pre-existing`, если изменение зависимостей её не
внесло.

```bash
.venv/bin/pip-audit --no-deps --requirement requirements.txt --format json \
  --progress-spinner off --timeout 30 \
  --cache-dir "$PWD/$RUN/.tools/pip-audit-cache" \
  > "$RUN/stage-1/raw/pip-audit.json" \
  2> "$RUN/stage-1/raw/pip-audit.err"
echo "$?" > "$RUN/stage-1/raw/pip-audit.exit"
```

`--no-deps` требует полностью закреплённого файла и не запускает pip-разрешение.
Создай `$RUN/.tools/pip-audit-cache`: без `--cache-dir` pip-audit может
попытаться писать в `~/Library/Caches/pip-audit`, что запрещено песочницей
workspace-write.
Если такого файла нет, пропусти инструмент с причиной; не запускай `--fix`,
не создавай временные окружения и не устанавливай зависимости.

- Код 0 — известных уязвимостей нет, 1 — есть; иное — сбой.
- Инструмент обращается к PyPI JSON API по сети; имена пакетов и версии уходят
  внешнему сервису, исходники — нет.
- JSON верхнего уровня — объект с `dependencies` и `fixes`; ищи
  `dependencies[].vulns[]`: `name`, `version`, `id`, `aliases`,
  `fix_versions`, `description`. Запись с пустым `vulns` — не находка.
- Если source не сообщает severity, не выдумывай её: в нормализованной
  находке допустимо `severity: unknown` и низкая уверенность.

## Semgrep

Semgrep пишет журнал и настройки в домашний каталог. В workspace-песочнице
это может быть запрещено, поэтому направь `XDG_CONFIG_HOME` и `XDG_CACHE_HOME`
внутрь `tmp` и создай их. Запускай `scan` только по файлам области и только
с явными правилами:

```bash
mkdir -p "$RUN/.tools/config" "$RUN/.tools/cache"
XDG_CONFIG_HOME="$PWD/$RUN/.tools/config" \
XDG_CACHE_HOME="$PWD/$RUN/.tools/cache" \
  .venv/bin/semgrep scan \
  --config p/python --config p/owasp-top-ten \
  --metrics=off --disable-version-check --error --json \
  --output "$RUN/stage-1/raw/semgrep.json" -- "${TARGETS[@]}" \
  > "$RUN/stage-1/raw/semgrep.stdout" \
  2> "$RUN/stage-1/raw/semgrep.stderr"
echo "$?" > "$RUN/stage-1/raw/semgrep.exit"
```

- Сеть нужна для загрузки правил `p/python` и `p/owasp-top-ten`. Код наружу
  не загружается; телеметрия отключена `--metrics=off`, проверка версии —
  `--disable-version-check`.
- С `--error` код 1 означает находки. Ненулевой код сам по себе не доказывает
  успех или сбой: проверь, что JSON существует и разбирается.
- `--output` может оставить stdout пустым; источник — файл.
- В JSON обязательны массивы `results` и `errors`. Непустой `errors` — это
  неполная проверка, даже если результаты есть. Ошибка загрузки правил или
  невалидный JSON — `failed`.
- Из `results[]` берутся `check_id`, `path`, `start.line`/`start.col`,
  `end.line`, `extra.message`, `extra.severity`, `extra.lines`,
  `extra.metadata`. `extra.severity` (ERROR/WARNING/INFO) — подсказка, а не
  готовая важность для итогового отчёта.

## Bandit

Запускай для затронутых Python-файлов. `-r` допустим и для переданных путей;
не сканируй им весь репозиторий вместо списка из области.

```bash
.venv/bin/bandit -q -r "${PY_FILES[@]}" -f json \
  -o "$RUN/stage-1/raw/bandit.json" \
  2> "$RUN/stage-1/raw/bandit.stderr"
echo "$?" > "$RUN/stage-1/raw/bandit.exit"
```

- 0 — находок нет, 1 — есть; другое — сбой. Проверь, что JSON содержит
  `results` и `errors`.
- `results[]` содержит `filename`, `line_number`, `test_id`, `test_name`,
  `issue_severity`, `issue_confidence`, `issue_text`, `code`, `more_info`.
- `issue_severity` нормализуй в high/medium/low, сохрани `test_id` в
  `sources`. Отдельно учитывай `issue_confidence`.

## Что нормализовать

Для каждого результата создай объект находки по схеме из
[reporting.md](reporting.md#находка). Идентификатор этапа 1:

- `S1-RUFF-001` — Ruff check;
- `S1-FORMAT-001` — Ruff format;
- `S1-AUDIT-001` — pip-audit;
- `S1-SEMGREP-001` — Semgrep;
- `S1-BANDIT-001` — Bandit.

Обязательны источник с правилом (например, `ruff:F401`, `bandit:B602`,
`semgrep:<check_id>`, `pip-audit:<vuln id>`), путь и строка, доказательство
(сообщение и фрагмент кода из вывода), предлагаемое исправление или явная
пометка, что его нет. `status` после этапа 1 — `candidate`: подтверждение
делает лид на этапе 4. Несколько сообщений об одной первопричине можно
объединить сразу, перечислив источники.

`ruff format --check` не даёт JSON: преврати его вывод в находки типа
`ruff-format:<rule>` или одну запись на файл с диапазоном, не цитируя весь
diff. Если вывод слишком велик, сохрани его и опиши в summary только число
затронутых файлов.

## Сбои и пропуски

- Инструмент отсутствует или не применим → `skipped` с конкретной причиной.
- Процесс упал, таймаут, пустой/невалидный JSON или `errors` после запуска →
  `failed` / `incomplete` с кодом возврата и последними строками stderr.
- Никогда не записывай «находок нет» для непроверенного инструмента.
- Если инструмент завершился успешно и находок нет, так и напиши отдельно.
- После разбора запиши в `stage-1/summary.md`: по строке на инструмент
  (статус, число находок), 1–3 главных находки и ограничения. Сырой JSON в
  сводку не вставляй.
