from flask import Flask

from app.config import Config
from app.extensions import db, migrate
from app.errors import register_error_handlers

from app.routes.health import health_bp
from app.routes.version import version_bp
from app.routes.disciplines import disciplines_bp
from app.routes.study_plans import study_plans_bp
from app.routes.groups import groups_bp
from app.routes.students import students_bp
from app.routes.grades import grades_bp
from app.routes.auth import auth_bp
from app.routes.web import web_bp
from app.routes.me import me_bp
from app.routes.admin import admin_bp
from app.commands import register_commands
from app.routes.schedules import schedules_bp
from app.observability import init_observability, register_secret_safe_logging


def create_app(config_class=Config):
    """Create and configure the Flask application instance."""
    app = Flask(__name__)
    app.config.from_object(config_class)
    secret_key = app.config.get("SECRET_KEY")
    if not app.config.get("TESTING") and not app.config.get("DEBUG") and (not secret_key or len(secret_key) < 32):
        raise RuntimeError("Production requires a SECRET_KEY of at least 32 characters")

    db.init_app(app)
    migrate.init_app(app, db)
    register_secret_safe_logging(app)
    register_error_handlers(app)

    app.register_blueprint(health_bp)
    app.register_blueprint(version_bp)
    app.register_blueprint(disciplines_bp)
    app.register_blueprint(study_plans_bp)
    app.register_blueprint(groups_bp)
    app.register_blueprint(students_bp)
    app.register_blueprint(grades_bp)
    app.register_blueprint(schedules_bp)

    app.register_blueprint(auth_bp)
    app.register_blueprint(web_bp)

    app.register_blueprint(me_bp)

    app.register_blueprint(admin_bp)

    init_observability(app)
    register_commands(app)

    return app
