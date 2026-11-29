"""HTTP endpoint exposing the running application version."""

from flask import Blueprint, current_app, jsonify


version_bp = Blueprint("version", __name__)


@version_bp.get("/version")
def version():
    """Return the immutable identifiers of the running release.

    ``version`` — релизный тег (APP_VERSION из окружения развёртывания);
    ``commit`` — коммит, из которого собран образ (запечён на сборке);
    ``digest`` — digest образа в registry (передан при развёртывании).
    """
    return jsonify(
        {
            "status": "ok",
            "version": current_app.config["APP_VERSION"],
            "commit": current_app.config["GIT_COMMIT"],
            "digest": current_app.config["IMAGE_DIGEST"],
        }
    ), 200
