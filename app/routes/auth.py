import logging

from flask import Blueprint, flash, g, redirect, render_template, request, session, url_for
from sqlalchemy import func, or_

from app.extensions import db
from app.models.user import User
from app.observability import event_logger, log_event


auth_bp = Blueprint("auth", __name__)
auth_log = event_logger("studenttrack.auth")


@auth_bp.before_app_request
def load_logged_in_user():
    user_id = session.get("user_id")

    if user_id is None:
        g.user = None
        return

    g.user = db.session.get(User, user_id)


@auth_bp.route("/register", methods=["GET", "POST"])
def register():
    if g.user is not None:
        return redirect(url_for("web.dashboard"))

    if request.method == "POST":
        username = request.form.get("username", "").strip()
        email = request.form.get("email", "").strip().lower()
        password = request.form.get("password", "")
        password_confirm = request.form.get("password_confirm", "")

        if len(username) < 3:
            flash("Имя пользователя должно содержать минимум 3 символа.", "error")
        elif len(username) > 50:
            flash("Имя пользователя слишком длинное.", "error")
        elif "@" not in email or len(email) > 120:
            flash("Укажите корректный email.", "error")
        elif len(password) < 8:
            flash("Пароль должен содержать минимум 8 символов.", "error")
        elif password != password_confirm:
            flash("Пароли не совпадают.", "error")
        elif User.query.filter(func.lower(User.username) == username.lower()).first():
            flash("Пользователь с таким именем уже существует.", "error")
        elif User.query.filter(func.lower(User.email) == email).first():
            flash("Пользователь с таким email уже существует.", "error")
        else:
            user = User(
                username=username,
                email=email,
                role=User.ROLE_STUDENT,
            )

            user.set_password(password)

            db.session.add(user)
            db.session.commit()

            # Событие домена. В details попадает только то, что не является
            # секретом: ни пароль, ни password_confirm, ни хеш сюда не идут.
            # Даже если разработчик передаст сюда request.form целиком,
            # JsonFormatter замаскирует поля по имени (см. redact_mapping).
            log_event(
                auth_log,
                "auth.register.success",
                user_id=user.id,
                username=user.username,
                role=user.role,
            )

            flash(
                "Регистрация завершена. Теперь войдите в аккаунт.",
                "success",
            )

            return redirect(url_for("auth.login"))

        log_event(
            auth_log,
            "auth.register.rejected",
            level=logging.WARNING,
            reason="validation_failed",
            form=dict(request.form),
        )

    return render_template("register.html")


@auth_bp.route("/login", methods=["GET", "POST"])
def login():
    if g.user is not None:
        return redirect(url_for("web.dashboard"))

    if request.method == "POST":
        identifier = request.form.get("identifier", "").strip().lower()
        password = request.form.get("password", "")

        user = User.query.filter(
            or_(
                func.lower(User.username) == identifier,
                func.lower(User.email) == identifier,
            )
        ).first()

        if user is None or not user.check_password(password):
            # Внимание: сюда намеренно передаётся request.form — это
            # демонстрация того, что маскирование работает на уровне
            # форматтера, а не по доброй воле вызывающего кода.
            log_event(
                auth_log,
                "auth.login.failure",
                level=logging.WARNING,
                reason="invalid_credentials",
                form=dict(request.form),
            )
            flash("Неверный логин/email или пароль.", "error")
        else:
            session.clear()
            session["user_id"] = user.id

            log_event(auth_log, "auth.login.success", user_id=user.id, role=user.role)

            return redirect(url_for("web.dashboard"))

    return render_template("login.html")


@auth_bp.post("/logout")
def logout():
    session.clear()

    return redirect(url_for("auth.login"))
