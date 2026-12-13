"""Заполнение стенда демонстрационными данными.

Зачем это нужно для ЛР8: доменные метрики ``studenttrack_students_total``
и ``studenttrack_grades_total`` считают реальные строки в базе. На пустой
базе они равны нулю, и панели дашборда выглядят нерабочими — невозможно
показать, что предметная метрика вообще связана с данными.

Скрипт идемпотентен: повторный запуск не создаёт дубликатов. Это важно,
потому что его гоняют и локально, и на стенде несколько раз.

Использование::

    python scripts/seed_demo_data.py            # добавить данные
    python scripts/seed_demo_data.py --reset    # очистить и заполнить заново

На стенде::

    docker exec lr8-app python scripts/seed_demo_data.py
"""

from __future__ import annotations

import argparse
import datetime
import random
import sys
from pathlib import Path

# Скрипт запускают и как модуль, и как файл из контейнера — добавляем
# корень проекта в путь, чтобы ``import app`` работал в обоих случаях.
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from app import create_app  # noqa: E402
from app.extensions import db  # noqa: E402
from app.models import (  # noqa: E402
    Discipline,
    Grade,
    Group,
    Schedule,
    Student,
    StudyPlan,
    User,
)

# ---------------------------------------------------------------- данные

GROUPS = [
    {"group_name": "ИС-21", "year": 2021, "curator": "Сидорова Анна Петровна"},
    {"group_name": "ИС-22", "year": 2022, "curator": "Кузнецов Дмитрий Олегович"},
    {"group_name": "ПИ-21", "year": 2021, "curator": "Морозова Елена Викторовна"},
    {"group_name": "ПИ-23", "year": 2023, "curator": "Волков Артём Сергеевич"},
]

STUDENTS = [
    ("Иванов Иван Иванович", "ИС-21", "ivanov@example.com"),
    ("Петрова Мария Сергеевна", "ИС-21", "petrova@example.com"),
    ("Смирнов Алексей Павлович", "ИС-21", "smirnov@example.com"),
    ("Козлова Дарья Андреевна", "ИС-21", "kozlova@example.com"),
    ("Новиков Егор Владимирович", "ИС-22", "novikov@example.com"),
    ("Фёдорова Ольга Игоревна", "ИС-22", "fedorova@example.com"),
    ("Морозов Никита Дмитриевич", "ИС-22", "morozov@example.com"),
    ("Волкова Анастасия Львовна", "ИС-22", "volkova@example.com"),
    ("Соколов Артём Романович", "ИС-22", "sokolov@example.com"),
    ("Лебедева Ксения Павловна", "ПИ-21", "lebedeva@example.com"),
    ("Кузнецов Максим Ильич", "ПИ-21", "kuznetsov@example.com"),
    ("Егорова Виктория Олеговна", "ПИ-21", "egorova@example.com"),
    ("Попов Даниил Александрович", "ПИ-23", "popov@example.com"),
    ("Семёнова Полина Максимовна", "ПИ-23", "semenova@example.com"),
    ("Голубев Тимофей Кириллович", "ПИ-23", "golubev@example.com"),
    ("Виноградова Алиса Денисовна", "ПИ-23", "vinogradova@example.com"),
]

DISCIPLINES = [
    "Базы данных",
    "Операционные системы",
    "Программная инженерия",
    "Компьютерные сети",
    "Веб-разработка",
    "Алгоритмы и структуры данных",
]

# Дисциплина → семестр, в котором она читается.
PLAN = {
    "Базы данных": 4,
    "Операционные системы": 4,
    "Программная инженерия": 5,
    "Компьютерные сети": 5,
    "Веб-разработка": 6,
    "Алгоритмы и структуры данных": 3,
}

SCHEDULE_SLOTS = [
    # weekday, начало, конец, кабинет
    (1, "09:00", "10:30", "301"),
    (1, "10:45", "12:15", "301"),
    (2, "09:00", "10:30", "204"),
    (3, "12:30", "14:00", "118"),
    (4, "09:00", "10:30", "204"),
    (5, "10:45", "12:15", "118"),
]

COMMENTS = [
    None,
    None,
    None,
    "Отличная работа на семинаре",
    "Требуется пересдача",
    None,
    "Активно участвовал в обсуждении",
]

DEMO_USERS = [
    # username, email, пароль, роль
    ("teacher", "teacher@example.com", "teacher123", User.ROLE_TEACHER),
    ("admin", "admin@example.com", "admin123", User.ROLE_ADMIN),
]


# ---------------------------------------------------------------- логика


def _get_or_create_group(name: str, year: int, curator: str) -> Group:
    group = Group.query.filter_by(group_name=name, year=year).first()
    if group is None:
        group = Group(group_name=name, year=year, curator=curator)
        db.session.add(group)
        db.session.flush()
    return group


def _get_or_create_discipline(name: str) -> Discipline:
    discipline = Discipline.query.filter_by(discipline_name=name).first()
    if discipline is None:
        discipline = Discipline(discipline_name=name)
        db.session.add(discipline)
        db.session.flush()
    return discipline


def reset() -> None:
    """Удалить все строки, сохранив схему.

    Порядок важен: сначала зависимые таблицы, иначе внешние ключи
    не дадут удалить родительские строки.
    """
    Grade.query.delete()
    Schedule.query.delete()
    StudyPlan.query.delete()
    User.query.delete()
    Student.query.delete()
    Group.query.delete()
    Discipline.query.delete()
    db.session.commit()


def seed() -> dict[str, int]:
    """Создать демонстрационные данные. Возвращает счётчики."""
    # Генератор нужен для правдоподобных демо-данных (разброс оценок и дат),
    # а не для криптографии. Фиксированный seed выбран намеренно: набор
    # должен воспроизводиться между запусками, иначе снимки «до» и «после»
    # релиза будут отличаться сами по себе.
    rng = random.Random(20251211)  # nosec B311

    groups: dict[str, Group] = {}
    for spec in GROUPS:
        groups[spec["group_name"]] = _get_or_create_group(spec["group_name"], spec["year"], spec["curator"])

    disciplines = {name: _get_or_create_discipline(name) for name in DISCIPLINES}

    # Учебные планы: каждая дисциплина закреплена за всеми группами.
    for group in groups.values():
        for name, semester in PLAN.items():
            exists = StudyPlan.query.filter_by(
                group_id=group.id,
                discipline_id=disciplines[name].id,
                semester=semester,
            ).first()
            if exists is None:
                db.session.add(
                    StudyPlan(
                        group_id=group.id,
                        discipline_id=disciplines[name].id,
                        semester=semester,
                    )
                )
    db.session.flush()

    # Расписание: по одному слоту на дисциплину для каждой группы.
    for group in groups.values():
        for (weekday, start, end, room), name in zip(SCHEDULE_SLOTS, DISCIPLINES, strict=False):
            start_h, start_m = (int(x) for x in start.split(":"))
            end_h, end_m = (int(x) for x in end.split(":"))
            exists = Schedule.query.filter_by(
                group_id=group.id,
                discipline_id=disciplines[name].id,
                weekday=weekday,
            ).first()
            if exists is None:
                db.session.add(
                    Schedule(
                        group_id=group.id,
                        discipline_id=disciplines[name].id,
                        weekday=weekday,
                        start_time=datetime.time(start_h, start_m),
                        end_time=datetime.time(end_h, end_m),
                        room=room,
                    )
                )
    db.session.flush()

    # Студенты.
    students: list[Student] = []
    for full_name, group_name, email in STUDENTS:
        student = Student.query.filter_by(email=email).first()
        if student is None:
            student = Student(
                full_name=full_name,
                email=email,
                group_id=groups[group_name].id,
                enrolled_at=datetime.date(groups[group_name].year, 9, 1),
            )
            db.session.add(student)
            students.append(student)
        else:
            students.append(student)
    db.session.flush()

    # Оценки: у каждого студента по 2–5 оценок по разным дисциплинам.
    discipline_list = list(disciplines.values())
    for student in students:
        already = Grade.query.filter_by(student_id=student.id).count()
        if already:
            continue
        count = rng.randint(2, 5)
        chosen = rng.sample(discipline_list, count)
        for discipline in chosen:
            db.session.add(
                Grade(
                    student_id=student.id,
                    discipline_id=discipline.id,
                    grade=rng.choice([3, 4, 4, 5, 5, 5]),
                    date=datetime.date(2025, rng.randint(9, 12), rng.randint(1, 28)),
                    comment=rng.choice(COMMENTS),
                )
            )
    db.session.flush()

    # Учётные записи для входа: преподаватель и администратор.
    for username, email, password, role in DEMO_USERS:
        if User.query.filter_by(username=username).first() is None:
            user = User(username=username, email=email, role=role)
            user.set_password(password)
            db.session.add(user)

    db.session.commit()

    return {
        "groups": Group.query.count(),
        "students": Student.query.count(),
        "disciplines": Discipline.query.count(),
        "grades": Grade.query.count(),
        "schedules": Schedule.query.count(),
        "study_plans": StudyPlan.query.count(),
        "users": User.query.count(),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--reset",
        action="store_true",
        help="удалить существующие данные перед заполнением",
    )
    args = parser.parse_args()

    app = create_app()
    with app.app_context():
        if args.reset:
            reset()
            print("Существующие данные удалены.")
        counts = seed()

    print("Демонстрационные данные созданы:")
    for name, value in counts.items():
        print(f"  {name:12} {value}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
