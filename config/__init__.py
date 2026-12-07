# config/__init__.py
# Явно загружаем Celery-приложение, чтобы оно регистрировалось при старте Django
from .celery import app as celery_app

__all__ = ('celery_app',)
