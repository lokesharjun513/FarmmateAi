"""Opt-in disposable PostgreSQL cluster, no application DB credentials."""

import os
import re
import secrets
import socket
import subprocess
import sys
from uuid import uuid4

import pytest
from sqlalchemy import create_engine, inspect, text
from sqlalchemy.orm import sessionmaker

from app.modules.ai_gateway.tests.helpers import (
    FakeAdapter,
    make_gateway,
    provider_cfg,
    seed_model,
)


@pytest.mark.skipif(
    os.getenv("GATEWAY_LOCAL_PG") != "1", reason="explicit local PostgreSQL only"
)
async def test_migration_cycle_and_restart(tmp_path):
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    assert port != 5432
    data = tmp_path / "cluster"
    pw = tmp_path / "pw"
    password = secrets.token_hex(24)
    pw.write_text(password + "\n")
    name = "gateway_test_" + uuid4().hex
    url = f"postgresql+psycopg://gateway:{password}@127.0.0.1:{port}/"
    env = {**os.environ, "DATABASE_URL": url + name, "APP_ENV": "testing"}

    def run(*args):
        # On Windows the server can inherit pg_ctl's pipe handles, keeping
        # communicate() open until the database stops.
        output = tmp_path / "command.log"
        with output.open("wb") as log:
            proc = subprocess.run(
                args, env=env, stdout=log, stderr=log, timeout=120, check=False
            )
        if proc.returncode:
            categories = re.findall(
                rb"^([\w.]+(?:Error|Exception)):", output.read_bytes(), re.MULTILINE
            )
            pytest.fail(
                f"{args[0]} {args[-1]} failed: exit {proc.returncode}, {categories}"
            )

    def migrate(*args):
        run(sys.executable, "-m", "alembic", *args)

    try:
        run(
            "initdb",
            "-D",
            data,
            "-U",
            "gateway",
            "-A",
            "scram-sha-256",
            "--pwfile",
            pw,
            "-E",
            "UTF8",
            "--locale=C",
        )
    finally:
        pw.unlink()
    run(
        "pg_ctl",
        "-D",
        data,
        "-l",
        tmp_path / "postgres.log",
        "-o",
        f"-p {port} -h 127.0.0.1",
        "-w",
        "start",
    )
    admin = create_engine(
        url + "postgres",
        isolation_level="AUTOCOMMIT",
        hide_parameters=True,
        connect_args={"connect_timeout": 5},
    )
    engine = create_engine(
        url + name, hide_parameters=True, connect_args={"connect_timeout": 5}
    )
    try:
        with admin.connect() as c:
            assert c.scalar(text("select inet_server_port()")) == port
            c.execute(text(f"create database {name}"))
        migrate("upgrade", "b3c4d5e6f7a8")
        before = set(inspect(engine).get_table_names())
        api_roles = ("anon", "authenticated", "service_role")
        with engine.begin() as c:
            for role in api_roles:
                c.execute(text(f"create role {role}"))
                c.execute(
                    text(f"alter default privileges in schema public grant all on tables to {role}")
                )
        expected = {
            "ai_providers",
            "ai_models",
            "ai_combos",
            "ai_combo_models",
            "ai_model_metrics",
            "ai_model_benchmarks",
            "knowledge_sources",
            "knowledge_categories",
            "knowledge_articles",
            "knowledge_translations",
            "knowledge_review_history",
        }
        migrate("upgrade", "head")
        assert set(inspect(engine).get_table_names()) == before | expected
        with engine.connect() as c:
            for table in expected:
                assert c.scalar(
                    text(
                        "select relrowsecurity from pg_class where oid = to_regclass(:table)"
                    ),
                    {"table": table},
                )
                for role in api_roles:
                    assert not c.scalar(
                        text(
                            "select has_table_privilege("
                            ":role, :table, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE')"
                        ),
                        {"role": role, "table": table},
                    )
        migrate("downgrade", "b3c4d5e6f7a8")
        assert set(inspect(engine).get_table_names()) == before
        migrate("upgrade", "head")
        factory = sessionmaker(engine, expire_on_commit=False, autoflush=False)
        cfg = provider_cfg()
        seed_model(factory, cfg, ["sample"], benchmarks={"sample": {"en": True}})
        first = make_gateway([cfg], {"p1": FakeAdapter("p1")}, factory)
        await first._sync_combo()
        await first.aclose()
        engine.dispose()
        second = make_gateway([cfg], {"p1": FakeAdapter("p1")}, factory)
        assert (
            await second.generate(system_prompt="test", user_prompt="soil")
        ).requested_model == "sample"
        await second.aclose()
    finally:
        engine.dispose()
        admin.dispose()
        run("pg_ctl", "-D", data, "-m", "fast", "-w", "stop")
