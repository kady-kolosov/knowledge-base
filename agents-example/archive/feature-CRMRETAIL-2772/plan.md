# Двухпроцессный запуск с разными пользователями Keycloak

**Статус:** Реализовано и проверено (коммит не выполнен — ожидает подтверждения).
**Дата утверждения плана:** 2026-12-17

---

## Цель
Уменьшить время выполнения прогона тестов в ~2 раза за счёт xdist-многопроцессности:
каждый воркер работает под своим пользователем Keycloak, модули распределяются
на освободившиеся воркеры.

## Модель
- Воркер `gw0` (и одиночный запуск) — `KEYCLOAK_USERNAME_SUZ1` / `KEYCLOAK_PASSWORD_SUZ1`
- Воркер `gw1` — `KEYCLOAK_USERNAME_SUZ2` / `KEYCLOAK_PASSWORD_SUZ2`
- 2026-12-17: переменные окружения переименованы (итоговые имена):
  `KEYCLOAK_USERNAME` → `KEYCLOAK_USERNAME_SUZ1`,
  `KEYCLOAK_PASSWORD` → `KEYCLOAK_PASSWORD_SUZ1`,
  `KEYCLOAK_SUZ_USERNAME` → `KEYCLOAK_USERNAME_SUZ2`,
  `KEYCLOAK_SUZ_PASSWORD` → `KEYCLOAK_PASSWORD_SUZ2`
- Пользователь закреплён за воркером: освободившийся воркер берёт следующий
  модуль, наследуя своего пользователя
- Распределение: `--dist loadscope` (модуль целиком в одном воркере) —
  сохраняет зависимость тестов `test_integration.py` через модульные списки
  `client_data_list` / `task_data_list` (финальный
  `test_check_all_message_from_rabbit` читает данные тестов-публикаторов)

## Реализация

### 1. `pages/base_page.py`
Добавлен резолвер `_resolve_keycloak_credentials()`:
- читает `PYTEST_XDIST_WORKER`: `None`/`gw0` → `KEYCLOAK_USERNAME_SUZ1`/`KEYCLOAK_PASSWORD_SUZ1`,
  `gw1` → `KEYCLOAK_USERNAME_SUZ2`/`KEYCLOAK_PASSWORD_SUZ2`,
  прочие воркеры → основной пользователь;
- при отсутствии SUZ-переменных — явный `ValueError` (вместо тихого отката,
  чтобы не было двух воркеров под одним аккаунтом);
- логирует имя переменной (не значение) при SUZ-пользователе;
- `keycloak_auth()` использует резолвер вместо прямых `os.getenv` —
  единственная точка потребления кред, вызовы `keycloak_auth()` в тестах
  не менялись;
- аннотации: `dict[str | None, tuple[str, str]]` — ключ `None` (одиночный
  запуск) покрыт типом, иначе Pylance reportCallIssue на перегрузках
  `dict.get` (`os.getenv()` возвращает `str | None`).

### 2. `pytest.ini`
`--dist loadscope` в addopts — безвреден для последовательного запуска;
CI не затронут (Jenkins перетирает addopts через `-o addopts=""`).

### 3. `GIGACODE.md`
- Таблица env-переменных: `KEYCLOAK_USERNAME_SUZ1` / `KEYCLOAK_PASSWORD_SUZ1` и
  `KEYCLOAK_USERNAME_SUZ2` / `KEYCLOAK_PASSWORD_SUZ2`.
- Комментарий к `pytest -n 2` о модели двух воркеров.

### Не менялось
- `requirements.txt` — `pytest-xdist==3.8.0` уже установлен;
- тесты и page objects (30+ вызовов `keycloak_auth()`), Jenkinsfile
  (поведение CI не изменилось — правится только документация ci/README.md).

## Верификация

| Проверка | Результат |
|---|---|
| `ruff check .` | All checks passed |
| `pytest -n 2 --collect-only` | 31 тест, ошибок нет |
| Резолвер: gw1 → SUZ-переменные | ✅ |
| Резолвер: одиночный запуск → основной пользователь | ✅ |
| Живой прогон 2 модулей (`-n 2`, по тесту на воркер) | 2 воркера, LoadScopeScheduling, gw1 авторизовался под вторым пользователем (итоговое имя `KEYCLOAK_USERNAME_SUZ2`) в CRM, 2 теста ≈ 2 мин |
| A/B: тот же тест под основным пользователем (одиночный запуск) | Passed — падение первого прогона не связано с изменением |

Примечание: разовый TimeoutError на переходе «Сделать действующим» в карточке
клиента (gw1) — флак стенда: не воспроизвёлся в повторном прогоне на gw1
и под основным пользователем.

## Ожидаемый эффект
Полный прогон `pytest -n 2` ≈ в 2 раза быстрее при равномерной загрузке
модулей (не измерено на полном прогоне — только микропрогон 2 тестов ≈ 2 мин);
интеграционные тесты остаются целиком в одном воркере.

## Коммит
Ожидает подтверждения пользователя. Предложено:

```
feat: run each xdist worker under its own Keycloak user

- gw0 (and single-process runs) keep KEYCLOAK_USERNAME_SUZ1/KEYCLOAK_PASSWORD_SUZ1
- gw1 uses KEYCLOAK_USERNAME_SUZ2/KEYCLOAK_PASSWORD_SUZ2, fails fast when unset
- add --dist loadscope to pytest.ini so a module stays on one worker
  (test_integration.py shares module-level state across its tests)
- document SUZ credentials and the two-worker model in GIGACODE.md
```

Файлы: `pages/base_page.py`, `pytest.ini`, `GIGACODE.md`, `ci/README.md`,
`.gigacode/summary/feature-CRMRETAIL-2772/summary.md` (+ `compress.md`),
`.gigacode/plans/xdist-two-workers-keycloak-plan.md`,
`.agents/plans/xdist-two-workers-keycloak-plan.md`
(без `notes/project_notes.md` — изменение пользователя, начатое до задачи).
