---
name: notion-interaction
description: >
  Interacts with the Notion API: authenticates, reads pages and block children
  with pagination, creates and appends blocks, updates block content and page
  properties, archives blocks and pages, and handles 401, 403, and other API
  errors. Use for any Notion API read or write operation.
---

# Взаимодействие с Notion API

## Подключение

Базовый URL: `https://api.notion.com/v1`.

Заголовки:

```http
Authorization: Bearer $NOTION_TOKEN
Notion-Version: 2022-06-28
```

- `NOTION_TOKEN` хранится в `.env`.
- `Content-Type: application/json` добавляй только к запросам с телом.
- Не выводи токен в сообщения, логи и файлы.

## Чтение

Страница или блок:

```http
GET /pages/{page_id}
GET /blocks/{block_id}
```

Дочерние блоки:

```http
GET /blocks/{block_id}/children?page_size=100
```

- `page_size` — до 100.
- Пагинация: `has_more` и `next_cursor`; передавай курсор как `start_cursor`.
- Не останавливайся на первой странице, если `has_more == true`.
- В ответе используй `results[].type`, `rich_text` и `has_children`; вложенные блоки читай отдельным запросом.

## Создание

Добавление блоков в страницу или блок:

```http
PATCH /blocks/{block_id}/children
```

```json
{
  "children": [
    {
      "object": "block",
      "type": "paragraph",
      "paragraph": {
        "rich_text": [
          { "type": "text", "text": { "content": "Текст" } }
        ]
      }
    }
  ],
  "after": "BLOCK_ID"
}
```

- `after` необязателен: без него блоки добавляются в конец.
- За один запрос — не более 100 блоков.
- Создание страницы: `POST /pages` с `parent` (`page_id` или `database_id`), `properties` и необязательным `children`.

## Изменение

Блок:

```http
PATCH /blocks/{block_id}
```

Передавай объект того же типа, что и блок, например:

```json
{
  "paragraph": {
    "rich_text": [
      { "type": "text", "text": { "content": "Новый текст" } }
    ]
  }
}
```

Свойства страницы:

```http
PATCH /pages/{page_id}
```

```json
{
  "properties": {}
}
```

Тип блока не меняется: обновляй содержимое в рамках существующего типа.

## Удаление

Блок:

```http
DELETE /blocks/{block_id}
```

Удаление архивирует блок. Страницу архивируй через:

```http
PATCH /pages/{page_id}
```

```json
{ "archived": true }
```

Удаляй и архивируй данные только по явному запросу пользователя. Перед удалением прочитай объект и убедись, что это нужный блок или страница.

## Ошибки

- **401** — проверь `NOTION_TOKEN` и права интеграции; не раскрывай секреты.
- **403** — проверь, открыта ли страница или база для интеграции. Если ответ пришёл HTML-страницей Cloudflare, это блокировка запросов, а не проблема токена: повтори позже.
- **400** — проверь структуру JSON и типы блоков.
- **404** — проверь `page_id`/`block_id` и права доступа.
- **429** — сработал rate limit: сделай паузу и повтори; не долби запросами.

## Ограничения

- Изменяй и удаляй данные только по явному запросу.
- Не считай операцию успешной, пока API не подтвердил её.
- После записи прочитай объект и проверь результат.
- Учитывай лимиты: до 100 блоков за запрос и около 2000 символов на один элемент `rich_text`.
