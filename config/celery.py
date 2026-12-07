# config/celery.py
# Шпаргалка: Инициализация Celery-приложения (фоновые задачи, например
# периодическая рассылка напоминаний о событиях календаря — families/tasks.py).

import os
from celery import Celery
from celery.schedules import crontab

os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'config.settings')

app = Celery('family_app')
app.config_from_object('django.conf:settings', namespace='CELERY')
app.autodiscover_tasks()

# Beat: проверяем напоминания каждую минуту
app.conf.beat_schedule = {
    'send-event-notifications-every-minute': {
        'task': 'families.tasks.send_event_notifications',
        'schedule': 60.0,
    },
}
