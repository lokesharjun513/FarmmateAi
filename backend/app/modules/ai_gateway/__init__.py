"""Universal OpenAI-compatible multi-provider AI gateway.

Public surface is intentionally small: callers use
:func:`app.modules.ai_gateway.service.get_gateway`. Importing this
package must stay side-effect free (no settings/DB access at import).
"""

__all__ = ("ComboGateway", "get_gateway")


def __getattr__(name: str):
    if name in __all__:
        from app.modules.ai_gateway import service

        return getattr(service, name)
    raise AttributeError(name)
