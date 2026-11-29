import logging
import time
from collections.abc import Generator, Iterator

import pytest
from dotenv import load_dotenv

load_dotenv()

logger = logging.getLogger(__name__)

_session_start_key: pytest.StashKey[float] = pytest.StashKey()


def _format_duration(seconds: float) -> str:
    """Форматирует длительность в виде мм:сс.

    Args:
        seconds: Длительность в секундах.

    Returns:
        Строка вида ``05:07``.
    """

    minutes, secs = divmod(int(seconds), 60)
    return f"{minutes:02d}:{secs:02d}"


@pytest.hookimpl(wrapper=True)
def pytest_runtest_makereport(
    item: pytest.Item, call: pytest.CallInfo
) -> Generator[None, pytest.TestReport, pytest.TestReport]:
    """Сохраняет отчёт о каждом этапе запуска теста в атрибут ``item``.

    Фикстура ``log_test_start_end`` читает отчёты после завершения теста,
    чтобы указать его статус.

    Args:
        item: Тест, для которого формируется отчёт.
        call: Информация о выполняемом этапе: setup, call или teardown.

    Yields:
        Управление hook-обёртке; значение ``yield`` — отчёт об этапе.

    Returns:
        Отчёт об этапе запуска теста; хук передаёт его дальше по цепочке.
    """

    report: pytest.TestReport = yield
    setattr(item, f"rep_{report.when}", report)
    return report


def pytest_sessionstart(session: pytest.Session) -> None:
    """Запоминает время начала сессии в хранилище конфигурации pytest.

    Args:
        session: Объект pytest-сессии.
    """

    session.config.stash[_session_start_key] = time.perf_counter()


def pytest_sessionfinish(session: pytest.Session, exitstatus: int) -> None:
    """Логирует общее время выполнения всех тестов.

    Args:
        session: Объект pytest-сессии.
        exitstatus: Код возврата pytest.
    """

    start_time = session.config.stash.get(_session_start_key, None)
    if start_time is None:
        return

    logger.info(
        "⏳ Общее время выполнения всех тестов: %s",
        _format_duration(time.perf_counter() - start_time),
    )


@pytest.fixture(autouse=True)
def log_test_start_end(request: pytest.FixtureRequest) -> Iterator[None]:
    """Логирует начало и конец каждого теста.

    В сообщении о завершении указывает статус теста и длительность выполнения.

    Args:
        request: Объект pytest с данными о текущем тесте.

    Yields:
        Управление тесту; после завершения теста записывает итог.
    """

    logger.info("🚀 Начало теста: %s", request.node.name)
    start_time = time.perf_counter()
    yield
    elapsed = time.perf_counter() - start_time
    report = getattr(request.node, "rep_call", None) or getattr(
        request.node, "rep_setup", None
    )
    status = report.outcome.upper() if report is not None else "UNKNOWN"
    logger.info(
        "🏁 Конец теста: %s | статус: %s\n⏳ Время выполнения теста: %s",
        request.node.name,
        status,
        _format_duration(elapsed),
    )


@pytest.fixture(scope="session")
def browser_context_args(browser_context_args: dict[str, object]) -> dict[str, object]:
    """Дополняет параметры браузерного контекста настройками проекта.

    Args:
        browser_context_args: Параметры контекста, подготовленные
            pytest-playwright.

    Returns:
        Параметры контекста с локалью ``ru-RU``, часовым поясом
        ``Europe/Moscow`` и окном 1440x900. Явно переданные параметры
        (например, ``--device``) имеют приоритет над значениями по умолчанию.
    """

    defaults = {
        "locale": "ru-RU",
        "timezone_id": "Europe/Moscow",
        "viewport": {"width": 1440, "height": 900},
    }
    return {**defaults, **browser_context_args}
