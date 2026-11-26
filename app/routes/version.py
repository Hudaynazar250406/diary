"""HTTP endpoint exposing the running application version."""

from flask import Blueprint, current_app, jsonify


version_bp = Blueprint("version", __name__)


@version_bp.get("/version")
def version():
    """Return the immutable version identifier of the running release."""
    return jsonify(
        {
            "status": "ok",
            "version": current_app.config["APP_VERSION"],
        }
    ), 200
