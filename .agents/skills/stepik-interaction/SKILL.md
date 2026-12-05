---
name: stepik-interaction
description: >
  Interacts with the Stepik API: generates STEPIK_ACCESS_TOKEN via
  client_credentials, authorizes requests, reads courses, sections, units,
  lessons, and steps with pagination and batch requests, and handles 401 and
  403. Use when accessing the Stepik API, checking access, or refreshing the
  token.
---

# Взаимодействие со Stepik API

## Подключение

Базовый URL: `https://stepik.org/api`.

- Публичные курсы доступны анонимно.
- Для записанных и платных курсов используй заголовок `Authorization: Bearer $STEPIK_ACCESS_TOKEN`.
- Токен хранится в `.env` в переменной `STEPIK_ACCESS_TOKEN`.

## Генерация STEPIK_ACCESS_TOKEN

Перед началом работы всегда получай новый токен по `client_credentials` и обновляй `.env`:

```bash
curl -X POST -d "grant_type=client_credentials" \
  -u "$STEPIK_CLIENT_ID:$STEPIK_CLIENT_SECRET" \
  https://stepik.org/oauth2/token/
```

- `STEPIK_CLIENT_ID` и `STEPIK_CLIENT_SECRET` берутся из `.env`.
- В ответе приходят `access_token`, `token_type` (`Bearer`), `expires_in` и `scope`.
- Обнови только строку `STEPIK_ACCESS_TOKEN`, не изменяя остальные переменные.
- Токен действует примерно 10 часов (`expires_in: 36000`).

Проверка: `GET /api/stepics/1`. У авторизованного пользователя `is_guest` равно `false`. Если ответ совпадает с анонимным и содержит гостевого пользователя, токен не принят.

Не создавай отдельный модуль или скрипт для получения токена (`stepik_auth.py`). Не выводи токен в сообщения и логи.

## Чтение

Цепочка получения материалов:

1. `GET /courses/{course_id}` → `sections`.
2. `GET /sections/{section_id}` → `units`.
3. `GET /units/{unit_id}` → `lesson`.
4. `GET /lessons/{lesson_id}` → `steps`.
5. `GET /steps/{step_id}` → содержимое шага.

Несколько шагов можно получить пакетно: `GET /steps?ids[]=1&ids[]=2`.

- Пагинация: `meta.has_next` и параметр `page`.
- Проверяй фактическую структуру ответа; не предполагай поля, которых нет.
- Содержимое лекции: `block.name == "text"`, HTML — в `block.text`.
- Типы заданий: `choice`, `code`, `string`, `math`.

## Изменение и удаление

В проекте Stepik API используется только для чтения: курсы, прогресс и решения не изменяются и не удаляются.

Не отправляй `POST`, `PATCH` или `DELETE` в Stepik без отдельного запроса. Если запись действительно нужна, сверь подходящий эндпоинт с документацией Stepik и согласуй действие с пользователем.

## Ошибки

- **401** — токен не принят. Прекрати повторные запросы, получи новый токен, обнови `.env` и повтори запрос.
- **403** — нет доступа к курсу или материалу (закрытый курс, нет записи). Не повторяй запрос вслепую: проверь доступ и сообщи пользователю.
- **429** — сработал rate limit: сделай паузу и повтори.
- **Сетевая ошибка или таймаут** — повтори запрос, не меняя токен.

## Ограничения

- По умолчанию API используется только для чтения.
- Не создавай модули и скрипты авторизации.
- Не раскрывай токены и содержимое `.env`.
