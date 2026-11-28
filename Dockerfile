# Dockerfile
# Образ для Django-приложения

# Базовый образ с Python 3.11
FROM python:3.11-slim

# Устанавливаем системные зависимости для PostgreSQL и компиляции
RUN apt-get update && apt-get install -y \
    postgresql-client \
    libpq-dev \
    gcc \
    && rm -rf /var/lib/apt/lists/*

# Рабочая директория в контейнере
WORKDIR /app

# Копируем requirements.txt и устанавливаем зависимости
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Копируем весь проект
COPY . .

# Открываем порт для Django
EXPOSE 8000

# Команда запуска (будет переопределена в docker-compose.yml)
CMD ["python", "manage.py", "runserver", "0.0.0.0:8000"]