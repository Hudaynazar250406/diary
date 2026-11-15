"""Tests for the release version endpoint."""


def test_version_returns_configured_release(app):
    """The endpoint reports the version injected by the environment."""
    app.config["APP_VERSION"] = "release-test"

    response = app.test_client().get("/version")

    assert response.status_code == 200
    assert response.get_json() == {
        "status": "ok",
        "version": "release-test",
    }


def test_version_has_development_default(app):
    """The endpoint remains useful during local development."""
    response = app.test_client().get("/version")

    assert response.status_code == 200
    assert response.get_json()["version"] == "dev"
