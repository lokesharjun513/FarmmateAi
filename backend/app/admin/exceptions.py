"""Admin portal control-flow exceptions."""

from __future__ import annotations


class AdminNotFound(Exception):
    """A requested administrative record does not exist."""
