import asyncio
import logging

from app.core.config import settings

_task = None


async def loop(gateway):
    while True:
        try:
            if settings.AI_AUTO_DISCOVERY:
                await gateway.discover(due_only=True)
            else:
                await gateway._run_db(gateway.initialize)
                if settings.AI_AUTO_BENCHMARK:
                    await gateway.run_benchmarks()
        except Exception as exc:  # noqa: BLE001 - keep maintenance alive without exposing exception details
            logging.getLogger(__name__).warning(
                "gateway maintenance failed: %s", type(exc).__name__
            )
        await asyncio.sleep(300)


def start_gateway_background(gateway):
    global _task
    if settings.ai_gateway_background_enabled and (_task is None or _task.done()):
        _task = asyncio.create_task(loop(gateway))


async def stop_gateway_background():
    global _task
    if _task:
        _task.cancel()
        await asyncio.gather(_task, return_exceptions=True)
        _task = None
