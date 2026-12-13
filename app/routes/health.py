import socket

from flask import Blueprint, current_app, jsonify
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError

from app.extensions import db

health_bp = Blueprint("health", __name__)


@health_bp.get("/health")
def health_check():
    """Служебный эндпоинт проверки работоспособности приложения.

    Поле ``instance`` — hostname контейнера: позволяет убедиться, что запросы
    распределяются между несколькими экземплярами приложения за балансировщиком.

    Поле ``checks.database`` показывает, отвечает ли база. Приложение при этом
    остаётся живым (liveness), но ``/health`` отдаёт 503 — это readiness:
    трафик на экземпляр, потерявший базу, направлять бессмысленно.
    Без разделения liveness/readiness при падении PostgreSQL orchestration
    начинает перезапускать приложение, хотя виновата база.
    """
    database_ok = True
    try:
        db.session.execute(text("SELECT 1"))
    except SQLAlchemyError:
        db.session.rollback()
        database_ok = False

    payload = {
        "status": "ok" if database_ok else "degraded",
        "instance": socket.gethostname(),
        "version": current_app.config.get("APP_VERSION", "dev"),
        "checks": {"database": "ok" if database_ok else "unavailable"},
    }
    return jsonify(payload), 200 if database_ok else 503


@health_bp.get("/health/live")
def liveness_check():
    """Liveness: процесс жив. Не обращается к базе намеренно.

    Если liveness проверяет базу, то падение PostgreSQL вызывает лавину
    перезапусков приложения, и восстановление занимает больше времени.
    """
    return jsonify({"status": "alive", "instance": socket.gethostname()}), 200
