"""Regression tests for the backend startup banner."""

from urllib.parse import urlsplit

import pytest

from app.core import startup_banner as banner
from app.core.config import settings


def make_context(**overrides) -> banner.BannerContext:
    values = dict(
        app_name="FarmMate AI",
        version="1.0.0",
        environment="development",
        port=8000,
        lan_ip="172.20.10.2",
        database="Connected",
        scheduler="Disabled",
        admin_portal="Disabled",
        admin_schema_pending=False,
        docs_enabled=True,
    )
    values.update(overrides)
    return banner.BannerContext(**values)


class TestServerPort:
    @pytest.mark.parametrize(
        ("argv", "environ", "expected"),
        [
            (["--port", "9123"], {}, 9123),
            (["--port=9124"], {}, 9124),
            ([], {"PORT": "9125"}, 9125),
            ([], {}, 8000),
            (["--port", "not-a-port"], {"PORT": "9126"}, 9126),
            (["--port", "0"], {"PORT": "9127"}, 9127),
            (["--port", "70000"], {}, 8000),
        ],
    )
    def test_port_resolution(self, argv, environ, expected):
        assert banner.resolve_server_port(argv, environ) == expected


class TestLanDetection:
    def test_uses_the_routed_source_address(self, monkeypatch):
        monkeypatch.setattr(banner, "_probe_udp_ipv4", lambda: "172.20.10.2")
        monkeypatch.setattr(banner, "_probe_hostname_ipv4", lambda: "10.0.0.9")
        assert banner.detect_lan_ipv4() == "172.20.10.2"

    def test_falls_back_to_hostname_lookup(self, monkeypatch):
        monkeypatch.setattr(banner, "_probe_udp_ipv4", lambda: None)
        monkeypatch.setattr(banner, "_probe_hostname_ipv4", lambda: "10.0.0.9")
        assert banner.detect_lan_ipv4() == "10.0.0.9"

    def test_unavailable_network_returns_none(self, monkeypatch):
        monkeypatch.setattr(banner, "_probe_udp_ipv4", lambda: None)
        monkeypatch.setattr(banner, "_probe_hostname_ipv4", lambda: None)
        assert banner.detect_lan_ipv4() is None

    def test_loopback_and_link_local_are_rejected(self, monkeypatch):
        monkeypatch.setattr(banner, "_probe_udp_ipv4", lambda: "127.0.0.1")
        monkeypatch.setattr(banner, "_probe_hostname_ipv4", lambda: "169.254.10.20")
        assert banner.detect_lan_ipv4() is None

    @pytest.mark.parametrize(
        "value", ["127.0.0.1", "169.254.1.2", "0.0.0.0", "", "bad"]
    )
    def test_unusable_addresses(self, value):
        assert not banner._usable_ipv4(value)

    @pytest.mark.parametrize("value", ["172.20.10.2", "192.168.1.11", "10.0.0.5"])
    def test_usable_addresses(self, value):
        assert banner._usable_ipv4(value)


class TestRendering:
    def test_local_and_lan_urls_use_the_actual_port(self):
        text = banner.build_banner(make_context(port=9123, lan_ip="10.1.2.3"))

        assert "http://127.0.0.1:9123/health" in text
        assert "http://10.1.2.3:9123/health" in text
        assert "http://127.0.0.1:9123/health/ready" in text
        assert "http://10.1.2.3:9123/health/ready" in text
        assert "http://127.0.0.1:9123/docs" in text

    def test_disabled_admin_portal_is_not_advertised(self):
        text = banner.build_banner(make_context(admin_portal="Disabled"))

        assert "Admin Portal" in text
        assert "Disabled" in text
        assert "/admin" not in text

    def test_enabled_admin_portal_advertises_links(self):
        text = banner.build_banner(make_context(admin_portal="Enabled"))

        assert "http://127.0.0.1:8000/admin" in text
        assert "http://127.0.0.1:8000/admin/login" in text
        assert "http://172.20.10.2:8000/admin/login" in text

    def test_production_hides_swagger_and_redoc(self):
        text = banner.build_banner(
            make_context(environment="production", docs_enabled=False)
        )

        assert "/docs" not in text
        assert "/redoc" not in text
        assert "/health" in text

    def test_lan_unavailable_is_explicit(self):
        text = banner.build_banner(make_context(lan_ip=None))

        assert "LAN URL unavailable" in text
        assert "http://127.0.0.1:8000/health" in text
        assert "None" not in text

    def test_pending_admin_schema_warns(self):
        text = banner.build_banner(make_context(admin_schema_pending=True))

        assert "Admin schema migrations are pending" in text
        assert "migration" in text

    def test_status_values_are_rendered(self):
        text = banner.build_banner(
            make_context(
                environment="production",
                database="Unavailable",
                scheduler="Enabled",
                admin_portal="Enabled",
            )
        )

        assert "production" in text
        assert "Unavailable" in text
        assert "Enabled" in text

    def test_color_output_is_opt_in(self):
        plain = banner.build_banner(make_context())
        colored = banner.build_banner(make_context(), color=True)

        assert "\033[" not in plain
        assert "\033[" in colored

    def test_no_color_environment_disables_ansi(self):
        assert not banner.supports_color(
            stream=type("Tty", (), {"isatty": lambda self: True})(),
            environ={"NO_COLOR": "1"},
        )


class TestSecrets:
    def test_url_credentials_and_query_are_redacted(self):
        redacted = banner.redact_url(
            "http://admin:password@10.0.0.1:8000/admin?token=abc#section"
        )

        assert redacted == "http://10.0.0.1:8000/admin"
        assert "password" not in redacted
        assert "token" not in redacted

    def test_banner_never_contains_configured_secrets(self):
        context = make_context(
            environment="production",
            admin_portal="Enabled",
            docs_enabled=False,
        )
        text = banner.build_banner(context)

        candidates: list[str] = []

        def collect(value: object) -> None:
            if value is None:
                return
            if hasattr(value, "get_secret_value"):
                value = value.get_secret_value()
            text_value = str(value)
            if len(text_value) >= 6:
                candidates.append(text_value)

        for name in ("AI_API_KEY", "JWT_SECRET_KEY", "ADMIN_SESSION_SECRET"):
            try:
                collect(getattr(settings, name, None))
            except Exception:
                pass

        password = urlsplit(settings.DATABASE_URL).password
        if password:
            candidates.append(password)

        assert candidates, "expected at least one configured secret"
        for secret in candidates:
            assert secret not in text
        assert "postgresql" not in text.lower()
        assert "supabase" not in text.lower()


class TestEmission:
    def test_banner_is_emitted_once(self, monkeypatch):
        class FakeLogger:
            def __init__(self):
                self.messages = []

            def info(self, template, *args):
                self.messages.append(template % args)

        fake = FakeLogger()
        monkeypatch.setattr(banner, "_printed", False)
        monkeypatch.setattr(banner, "_startup_logger", lambda: fake)

        assert banner.emit_startup_banner("first") is True
        assert banner.emit_startup_banner("second") is False
        assert fake.messages == ["first"]
