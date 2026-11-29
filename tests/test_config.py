import pytest

from app import create_app
from app.config import Config


@pytest.mark.parametrize("secret_key", [None, "", "short"])
def test_production_rejects_weak_secret_key(secret_key):
    class ProductionConfig:
        DEBUG = False
        TESTING = False
        SECRET_KEY = secret_key

    with pytest.raises(RuntimeError, match="Production requires a SECRET_KEY"):
        create_app(ProductionConfig)


def test_engine_checks_connection_before_use():
    """После перезапуска БД приложение не должно отдавать 500 на первом запросе."""
    assert Config.SQLALCHEMY_ENGINE_OPTIONS["pool_pre_ping"] is True
