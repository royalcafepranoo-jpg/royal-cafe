"""The container entrypoint must migrate first and never serve on a failed migration."""

import pytest

from app import serve


def test_migrates_before_serving_on_render_port(monkeypatch: pytest.MonkeyPatch) -> None:
    calls: list[tuple] = []
    monkeypatch.setenv("PORT", "10000")
    monkeypatch.setattr(serve.command, "upgrade", lambda cfg, rev: calls.append(("migrate", rev)))
    monkeypatch.setattr(
        serve.uvicorn, "run", lambda app, **kw: calls.append(("serve", app, kw["port"]))
    )
    serve.main()
    assert calls == [("migrate", "head"), ("serve", "app.main:app", 10000)]


def test_does_not_serve_when_migration_fails(monkeypatch: pytest.MonkeyPatch) -> None:
    def fail(*_args) -> None:
        raise RuntimeError("database unreachable")

    monkeypatch.setattr(serve.command, "upgrade", fail)
    monkeypatch.setattr(serve.uvicorn, "run", lambda *a, **k: pytest.fail("served anyway"))
    with pytest.raises(RuntimeError):
        serve.main()
