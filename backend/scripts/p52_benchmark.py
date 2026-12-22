"""P5.2 benchmark harness for the dashboard hot path.

Runs only against an authorized disposable PostgreSQL database: the target
must pass the P5.1.3 migration guard (APP_ENV=test, loopback, non-5432,
disposable database name) and the runtime server-identity check. External
weather/AI providers are mocked at the dashboard service boundary.

Usage (from backend/):
    python -m scripts.p52_benchmark `
        --database-url "postgresql+psycopg://postgres@127.0.0.1:PORT/p52_perf_test" `
        --size medium --label baseline --output "logs/p52_baseline_medium.json"
"""

from __future__ import annotations

import argparse
import asyncio
import contextvars
import ctypes
import json
import os
import re
import statistics
import time
import uuid
from datetime import date, datetime, timedelta, timezone

_req_ctx = contextvars.ContextVar("p52_request", default=None)

SIZES = {
    "small": {"farms": 1, "crops_per_farm": 1, "stages_per_crop": 3,
              "activities_per_crop": 10, "notifications": 5, "chat_messages": 4},
    "medium": {"farms": 5, "crops_per_farm": 2, "stages_per_crop": 5,
               "activities_per_crop": 30, "notifications": 50, "chat_messages": 20},
    "large": {"farms": 20, "crops_per_farm": 3, "stages_per_crop": 6,
              "activities_per_crop": 60, "notifications": 200, "chat_messages": 60},
}

USER_ID = uuid.UUID(int=1001)
FARMER_ID = uuid.UUID(int=1002)
SESSION_ID = uuid.UUID(int=1003)


# ---------------------------------------------------------------------------
# Process / memory helpers
# ---------------------------------------------------------------------------

class _PROCESS_MEMORY_COUNTERS(ctypes.Structure):
    _fields_ = [
        ("cb", ctypes.c_ulong),
        ("PageFaultCount", ctypes.c_ulong),
        ("PeakWorkingSetSize", ctypes.c_size_t),
        ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
        ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t),
        ("PeakPagefileUsage", ctypes.c_size_t),
    ]


def working_set_mb() -> float | None:
    if os.name != "nt":
        return None
    counters = _PROCESS_MEMORY_COUNTERS()
    counters.cb = ctypes.sizeof(counters)
    get_process = ctypes.windll.kernel32.GetCurrentProcess
    get_process.restype = ctypes.c_void_p
    handle = get_process()
    get_memory = ctypes.windll.psapi.GetProcessMemoryInfo
    get_memory.argtypes = [
        ctypes.c_void_p,
        ctypes.POINTER(_PROCESS_MEMORY_COUNTERS),
        ctypes.c_ulong,
    ]
    if not get_memory(
        handle, ctypes.byref(counters), counters.cb
    ):
        return None
    return round(counters.WorkingSetSize / (1024 * 1024), 1)


def log(message: str) -> None:
    print(f"[p52] {message}", flush=True)


# ---------------------------------------------------------------------------
# Arguments / safety
# ---------------------------------------------------------------------------

def parse_args(argv=None):
    parser = argparse.ArgumentParser(description="P5.2 disposable-PG benchmark")
    parser.add_argument("--database-url", required=True)
    parser.add_argument("--size", choices=sorted(SIZES), default="medium")
    parser.add_argument("--label", default="optimized")
    parser.add_argument("--output", required=True)
    parser.add_argument("--requests", type=int, default=30,
                        help="minimum requests per concurrency level")
    parser.add_argument("--concurrency", default="1,5,10,25")
    return parser.parse_args(argv)


def configure_environment(database_url: str):
    """Validate the disposable target before importing app settings/engine."""
    from app.core.migration_safety import assert_migration_allowed

    target = assert_migration_allowed("test", database_url)
    os.environ["APP_ENV"] = "test"
    os.environ["DATABASE_URL"] = database_url
    return target


# ---------------------------------------------------------------------------
# Instrumentation
# ---------------------------------------------------------------------------

def attach_instrumentation(engine):
    from sqlalchemy import event

    @event.listens_for(engine, "before_cursor_execute")
    def _before(conn, cursor, statement, parameters, context, executemany):
        context._p52_started = time.perf_counter()

    @event.listens_for(engine, "after_cursor_execute")
    def _after(conn, cursor, statement, parameters, context, executemany):
        started = getattr(context, "_p52_started", None)
        if started is None:
            return
        record = _req_ctx.get()
        if record is not None:
            record["queries"] += 1
            record["db_time"] += time.perf_counter() - started
            if record.get("profile"):
                fingerprint = (_WHITESPACE_RE.sub(" ", statement).strip())[:240]
                statements = record.setdefault("statements", {})
                statements[fingerprint] = statements.get(fingerprint, 0) + 1


_WHITESPACE_RE = re.compile(r"\s+")


def attach_pool_instrumentation(engine):
    from sqlalchemy import event

    state = {"current": 0, "max": 0, "checkouts": 0, "checkins": 0}

    @event.listens_for(engine, "checkout")
    def _checkout(dbapi_connection, connection_record, connection_proxy):
        state["current"] += 1
        state["checkouts"] += 1
        state["max"] = max(state["max"], state["current"])

    @event.listens_for(engine, "checkin")
    def _checkin(dbapi_connection, connection_record):
        state["current"] = max(0, state["current"] - 1)
        state["checkins"] += 1

    return state


# ---------------------------------------------------------------------------
# Synthetic data (never real farmer data)
# ---------------------------------------------------------------------------

def seed(engine, size: str) -> dict:
    from sqlalchemy import text

    cfg = SIZES[size]
    today = date.today()
    counts = dict(cfg)

    with engine.begin() as conn:
        conn.execute(text("TRUNCATE TABLE users CASCADE"))
        conn.execute(
            text(
                "INSERT INTO users (id, full_name, mobile, email, password_hash, is_active) "
                "VALUES (:id, 'Perf Farmer', '9000000001', 'perf@example.test', 'x', true)"
            ),
            {"id": USER_ID},
        )
        conn.execute(
            text(
                "INSERT INTO farmers (id, user_id, preferred_language, onboarding_completed, profile_completion) "
                "VALUES (:id, :uid, 'English', true, 50)"
            ),
            {"id": FARMER_ID, "uid": USER_ID},
        )

        for i in range(cfg["farms"]):
            farm_id = uuid.UUID(int=10000 + i)
            conn.execute(
                text(
                    "INSERT INTO farms (id, farmer_id, farm_name, state, district, mandal, village, "
                    "latitude, longitude, timezone, land_area, land_unit, is_primary) "
                    "VALUES (:id, :fid, :name, 'Andhra Pradesh', 'Nellore', 'Kavali', 'Ramapuram', "
                    ":lat, :lon, 'Asia/Kolkata', :area, :unit, :primary)"
                ),
                {
                    "id": farm_id,
                    "fid": FARMER_ID,
                    "name": f"Perf Farm {i}",
                    "lat": 14.6,
                    "lon": 79.6,
                    "area": 1.5 + i,
                    "unit": "Acres" if i % 2 == 0 else "Hectares",
                    "primary": i == 0,
                },
            )

            for k in range(cfg["crops_per_farm"]):
                crop_id = uuid.UUID(int=20000 + i * 100 + k)
                conn.execute(
                    text(
                        "INSERT INTO crop_seasons (id, farm_id, crop_name, land_area, land_unit, "
                        "season, year, sowing_date, expected_harvest_date, status, is_active) "
                        "VALUES (:id, :farm, :name, 1.0, 'Acres', 'RABI', :year, :sowing, :harvest, "
                        "'ACTIVE', true)"
                    ),
                    {
                        "id": crop_id,
                        "farm": farm_id,
                        "name": f"Crop {i}-{k}",
                        "year": today.year,
                        "sowing": today - timedelta(days=30),
                        "harvest": today + timedelta(days=90),
                    },
                )

                for s in range(cfg["stages_per_crop"]):
                    stage_status = (
                        "ACTIVE" if s == 1
                        else "COMPLETED" if s < 1
                        else "PENDING"
                    )
                    conn.execute(
                        text(
                            "INSERT INTO crop_stages (id, crop_season_id, name, stage_order, "
                            "start_day, end_day, status) VALUES "
                            "(:id, :crop, :name, :order, :start, :end, :status)"
                        ),
                        {
                            "id": uuid.UUID(int=30000 + i * 1000 + k * 100 + s),
                            "crop": crop_id,
                            "name": f"Stage {s}",
                            "order": s + 1,
                            "start": s * 10 + 1,
                            "end": (s + 1) * 10,
                            "status": stage_status,
                        },
                    )

                for a in range(cfg["activities_per_crop"]):
                    scheduled = today + timedelta(days=(a % 9) - 4)
                    status = ("PENDING", "COMPLETED", "SKIPPED")[a % 3]
                    conn.execute(
                        text(
                            "INSERT INTO activities (id, crop_season_id, activity_type, title, "
                            "scheduled_date, completed_date, status, priority, source) VALUES "
                            "(:id, :crop, 'IRRIGATION', :title, :scheduled, :completed, "
                            ":status, 'MEDIUM', 'AI_PLANNED')"
                        ),
                        {
                            "id": uuid.UUID(int=40000 + i * 10000 + k * 1000 + a),
                            "crop": crop_id,
                            "title": f"Activity {a}",
                            "scheduled": scheduled,
                            "completed": scheduled if status == "COMPLETED" else None,
                            "status": status,
                        },
                    )

        for n in range(cfg["notifications"]):
            conn.execute(
                text(
                    "INSERT INTO notifications (id, farmer_id, title, message, type, "
                    "priority, is_read) VALUES (:id, :fid, :title, 'Synthetic', 'SYSTEM', "
                    "'MEDIUM', :read)"
                ),
                {
                    "id": uuid.UUID(int=50000 + n),
                    "fid": FARMER_ID,
                    "title": f"Notification {n}",
                    "read": n % 3 == 0,
                },
            )

        now = datetime.now(timezone.utc)
        conn.execute(
            text(
                "INSERT INTO ask_fm_sessions (id, farmer_id, status, started_at, "
                "last_activity_at, expires_at) VALUES (:id, :fid, 'ACTIVE', :now, :now, :expires)"
            ),
            {"id": SESSION_ID, "fid": FARMER_ID, "now": now,
             "expires": now + timedelta(hours=1)},
        )
        for m in range(cfg["chat_messages"]):
            conn.execute(
                text(
                    "INSERT INTO ask_fm_messages (id, session_id, message_order, role, content) "
                    "VALUES (:id, :sid, :order, :role, :content)"
                ),
                {
                    "id": uuid.UUID(int=60000 + m),
                    "sid": SESSION_ID,
                    "order": m,
                    "role": "USER" if m % 2 == 0 else "ASSISTANT",
                    "content": f"Synthetic message {m}",
                },
            )

    counts["activities"] = cfg["farms"] * cfg["crops_per_farm"] * cfg["activities_per_crop"]
    counts["crop_seasons"] = cfg["farms"] * cfg["crops_per_farm"]
    log(f"seeded {size}: {counts}")
    return counts


# ---------------------------------------------------------------------------
# External providers are mocked at the provider boundary (no paid/network
# calls). Service logic, weather cache, advisor planning and SQL still run.
# ---------------------------------------------------------------------------

EXTERNAL_CALLS = {"weather": 0, "ai": 0}


def _weather_payload(today: date) -> dict:
    day = today.isoformat()
    return {
        "location": {
            "name": "Ramapuram",
            "region": "Andhra Pradesh",
            "country": "India",
            "tz_id": "Asia/Kolkata",
        },
        "current": {
            "temp_c": 28.0,
            "wind_kph": 5.0,
            "wind_dir": "E",
            "humidity": 60,
            "feelslike_c": 29.0,
            "pressure_mb": 1012.0,
            "vis_km": 10.0,
            "uv": 6.0,
            "precip_mm": 0.0,
            "last_updated": f"{day} 08:00",
            "condition": {"code": 1000, "text": "Sunny"},
        },
        "forecast": {
            "forecastday": [
                {
                    "date": day,
                    "day": {
                        "maxtemp_c": 31.0,
                        "mintemp_c": 20.0,
                        "daily_chance_of_rain": 10,
                        "totalprecip_mm": 0.0,
                        "condition": {"code": 1000, "text": "Sunny"},
                    },
                    "astro": {
                        "sunrise": "06:20 AM",
                        "sunset": "05:40 PM",
                    },
                    "hour": [
                        {
                            "time": f"{day} 08:00",
                            "temp_c": 28.0,
                            "chance_of_rain": 10,
                            "condition": {"code": 1000, "text": "Sunny"},
                        },
                    ],
                },
            ],
        },
    }


AI_MOCK_RESPONSE = json.dumps(
    {
        "summary": "Synthetic advice.",
        "warnings": [],
        "recommendations": ["Irrigate lightly."],
        "priority": "LOW",
    }
)


def patch_external_services():
    from app.modules.ai_engine.providers.ai_provider import AIProvider
    from app.modules.weather.cache import default_weather_cache
    from app.modules.weather.provider import WeatherProvider
    from app.modules.weather.service import _last_forced_refresh

    today = date.today()

    async def fake_weather(self, latitude, longitude, correlation_id=None):
        EXTERNAL_CALLS["weather"] += 1
        return _weather_payload(today)

    async def fake_ai(
        self,
        *,
        system_prompt,
        user_prompt,
        temperature=None,
        max_tokens=None,
    ):
        EXTERNAL_CALLS["ai"] += 1
        self.last_status_code = 200
        return AI_MOCK_RESPONSE

    WeatherProvider.get_current_weather = fake_weather
    AIProvider.generate = fake_ai
    default_weather_cache._entries.clear()
    default_weather_cache._inflight.clear()
    _last_forced_refresh.clear()


# ---------------------------------------------------------------------------
# Scenarios
# ---------------------------------------------------------------------------

def _percentile(sorted_values, fraction):
    if not sorted_values:
        return None
    index = min(len(sorted_values) - 1, int(round(fraction * (len(sorted_values) - 1))))
    return sorted_values[index]


def _ms(seconds):
    return round(seconds * 1000, 2)


def summarize(latencies, records, errors, wall, payload):
    ordered = sorted(latencies)
    query_counts = sorted(r["queries"] for r in records)
    db_times = sorted(r["db_time"] for r in records)
    return {
        "requests": len(latencies),
        "errors": errors,
        "error_rate": round(errors / len(latencies), 4) if latencies else None,
        "throughput_req_s": round(len(latencies) / wall, 2) if wall else None,
        "latency_ms": {
            "p50": _ms(_percentile(ordered, 0.50)),
            "p95": _ms(_percentile(ordered, 0.95)),
            "p99": _ms(_percentile(ordered, 0.99)),
            "mean": _ms(statistics.fmean(ordered)) if ordered else None,
        },
        "sql_queries_per_request": {
            "median": statistics.median(query_counts) if query_counts else None,
            "min": query_counts[0] if query_counts else None,
            "max": query_counts[-1] if query_counts else None,
        },
        "db_time_ms": {
            "median": _ms(statistics.median(db_times)) if db_times else None,
            "p95": _ms(_percentile(db_times, 0.95)),
        },
        "max_payload_bytes": payload,
    }


async def _single_request(client, headers, *, profile=False):
    record = {"queries": 0, "db_time": 0.0}
    if profile:
        record["profile"] = True
    before_calls = dict(EXTERNAL_CALLS)
    _req_ctx.set(record)
    started = time.perf_counter()
    response = await client.get("/api/v1/dashboard", headers=headers)
    elapsed = time.perf_counter() - started
    _req_ctx.set(None)
    return response, elapsed, record, {
        key: EXTERNAL_CALLS[key] - before_calls[key]
        for key in EXTERNAL_CALLS
    }


def _request_summary(elapsed, record, response, external_calls):
    summary = {
        "latency_ms": _ms(elapsed),
        "sql_queries": record["queries"],
        "db_time_ms": _ms(record["db_time"]),
        "payload_bytes": len(response.content),
        "external_calls": external_calls,
    }
    if record.get("statements"):
        summary["sql_statements"] = [
            {"count": count, "statement": statement}
            for statement, count in sorted(
                record["statements"].items(),
                key=lambda item: (-item[1], item[0]),
            )
        ]
    return summary


async def run_scenarios(app, token, concurrency_levels, minimum_requests, pool_state):
    import httpx

    transport = httpx.ASGITransport(app=app)
    headers = {"Authorization": f"Bearer {token}"}
    results = {}

    async with httpx.AsyncClient(transport=transport, base_url="http://p52.local") as client:
        log("cold request (first connection, empty plan cache, empty weather cache)")
        cold_response, cold_latency, cold_record, cold_calls = await _single_request(
            client, headers, profile=True
        )
        if cold_response.status_code != 200:
            raise RuntimeError(
                f"cold dashboard request failed: {cold_response.status_code} "
                f"{cold_response.text[:500]}"
            )
        cold = _request_summary(
            cold_latency, cold_record, cold_response, cold_calls
        )
        log(f"cold: { {k: v for k, v in cold.items() if k != 'sql_statements'} }")

        for _ in range(3):
            await client.get("/api/v1/dashboard", headers=headers)

        log("warm single request (populated weather/plan caches)")
        warm_response, warm_latency, warm_record, warm_calls = await _single_request(
            client, headers, profile=True
        )
        if warm_response.status_code != 200:
            raise RuntimeError(
                f"warm dashboard request failed: {warm_response.status_code} "
                f"{warm_response.text[:500]}"
            )
        warm = _request_summary(
            warm_latency, warm_record, warm_response, warm_calls
        )
        log(f"warm: { {k: v for k, v in warm.items() if k != 'sql_statements'} }")

        for concurrency in concurrency_levels:
            per_worker = max(3, minimum_requests // concurrency)
            latencies, records = [], []
            errors = 0
            payload = 0
            lock = asyncio.Lock()
            before_calls = dict(EXTERNAL_CALLS)

            async def worker():
                nonlocal errors, payload
                for _ in range(per_worker):
                    record = {"queries": 0, "db_time": 0.0}
                    _req_ctx.set(record)
                    started = time.perf_counter()
                    response = await client.get("/api/v1/dashboard", headers=headers)
                    elapsed = time.perf_counter() - started
                    async with lock:
                        latencies.append(elapsed)
                        records.append(record)
                        if response.status_code != 200:
                            errors += 1
                        payload = max(payload, len(response.content))

            wall_start = time.perf_counter()
            await asyncio.gather(*[worker() for _ in range(concurrency)])
            wall = time.perf_counter() - wall_start

            summary = summarize(latencies, records, errors, wall, payload)
            summary["pool"] = dict(pool_state)
            summary["external_calls"] = {
                key: EXTERNAL_CALLS[key] - before_calls[key]
                for key in EXTERNAL_CALLS
            }
            results[str(concurrency)] = summary
            log(
                f"concurrency={concurrency}: p50={summary['latency_ms']['p50']}ms "
                f"p95={summary['latency_ms']['p95']}ms q/req={summary['sql_queries_per_request']['median']} "
                f"err={summary['error_rate']} calls={summary['external_calls']}"
            )

    return {"cold": cold, "warm": warm, "levels": results}


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def main(argv=None) -> int:
    args = parse_args(argv)
    target = configure_environment(args.database_url)
    log(f"authorized disposable target: {target.display}")

    from app.core.migration_safety import verify_server_identity
    from app.database.session import engine

    with engine.connect() as connection:
        verify_server_identity(connection, target)
        connection.rollback()

    memory_start = working_set_mb()
    attach_instrumentation(engine)
    pool_state = attach_pool_instrumentation(engine)
    dataset = seed(engine, args.size)

    from app.main import app
    from app.modules.identity.jwt import create_access_token

    patch_external_services()
    token = create_access_token(str(USER_ID))

    levels = [int(value) for value in args.concurrency.split(",") if value.strip()]
    memory_after_seed = working_set_mb()
    measurements = asyncio.run(
        run_scenarios(app, token, levels, args.requests, pool_state)
    )
    memory_end = working_set_mb()

    result = {
        "label": args.label,
        "size": args.size,
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "target": target.display,
        "postgres": "disposable PostgreSQL",
        "dataset": dataset,
        "external_providers": "mocked at provider boundary (WeatherProvider, AIProvider)",
        "mocks": {
            "weather": "WeatherProvider.get_current_weather",
            "ai": "AIProvider.generate",
        },
        "cold": measurements["cold"],
        "warm": measurements["warm"],
        "cache": {
            "cold": measurements["cold"],
            "warm": measurements["warm"],
        },
        "levels": measurements["levels"],
        "pool": dict(pool_state),
        "memory_working_set_mb": {
            "start": memory_start,
            "after_seed": memory_after_seed,
            "end": memory_end,
        },
        "notes": [
            "In-process ASGI benchmark (httpx ASGITransport), single uvicorn-equivalent worker.",
            "Synchronous SQLAlchemy calls in async endpoints serialize on the event loop.",
            "External weather/AI HTTP is mocked at the provider boundary; service logic, weather cache and SQL run for real.",
            "Local benchmark numbers are not production capacity claims.",
        ],
    }

    with open(args.output, "w", encoding="utf-8") as handle:
        json.dump(result, handle, indent=2)
    log(f"wrote {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
