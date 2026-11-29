"""Tests for the release version endpoint."""


def test_version_returns_configured_release(app):
    """The endpoint reports version, commit and digest from configuration."""
    app.config["APP_VERSION"] = "release-test"
    app.config["GIT_COMMIT"] = "abc1234"
    app.config["IMAGE_DIGEST"] = "sha256:feedface"

    response = app.test_client().get("/version")

    assert response.status_code == 200
    assert response.get_json() == {
        "status": "ok",
        "version": "release-test",
        "commit": "abc1234",
        "digest": "sha256:feedface",
    }


def test_version_has_development_default(app):
    """The endpoint remains useful during local development."""
    response = app.test_client().get("/version")

    body = response.get_json()
    assert response.status_code == 200
    assert body["version"] == "dev"
    assert body["commit"] == "unknown"
    assert body["digest"] == ""
