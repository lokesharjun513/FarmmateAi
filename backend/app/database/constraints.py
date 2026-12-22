"""Dialect-aware CHECK expressions shared by ORM models.

The expression is rendered at DDL-compile time for the target engine,
so the same metadata can build both the SQLite unit-test schema and the
PostgreSQL production schema. Choosing the dialect at import time from
``settings.DATABASE_URL`` is not safe: a test process pins the URL to
SQLite before importing models, then may create the schema on a
PostgreSQL engine (or vice versa).
"""

from __future__ import annotations

from typing import ClassVar

from sqlalchemy.ext.compiler import compiles
from sqlalchemy.sql.expression import ColumnElement
from sqlalchemy.sql.visitors import InternalTraversal

_POSTGRES_BASE = "pin_code ~ '^[1-9][0-9]{5}$'"
_SQLITE_BASE = "pin_code GLOB '[1-9][0-9][0-9][0-9][0-9][0-9]'"


class PinCodeCheck(ColumnElement):
    """Six-digit Indian PIN code CHECK expression (``^[1-9][0-9]{5}$``).

    ``nullable=True`` renders the farm variant that also accepts NULL.
    """

    inherit_cache = True
    _traverse_internals: ClassVar[list[tuple[str, object]]] = [
        ("nullable", InternalTraversal.dp_boolean),
    ]

    def __init__(self, nullable: bool = False) -> None:
        self.nullable = nullable
        super().__init__()

    def _render(self, base: str) -> str:
        if self.nullable:
            return f"pin_code IS NULL OR ({base})"
        return base


@compiles(PinCodeCheck, "postgresql")
def _compile_pin_code_postgresql(element, compiler, **kw) -> str:
    return element._render(_POSTGRES_BASE)


@compiles(PinCodeCheck, "sqlite")
def _compile_pin_code_sqlite(element, compiler, **kw) -> str:
    return element._render(_SQLITE_BASE)
