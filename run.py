from app import create_app


app = create_app()

if __name__ == "__main__":
    app.run(
        # Приложение слушает цикл обратного интерфейса внутри контейнера,
        # наружу публикуется только порт nginx (см. docker-compose.yml).
        host="0.0.0.0",  # nosec B104
        port=app.config["APP_PORT"],
        debug=app.config["DEBUG"],
    )
