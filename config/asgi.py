# config/asgi.py
# ASGI-конфигурация для Django Channels (WebSocket)

import os
from django.core.asgi import get_asgi_application

# Устанавливаем настройки Django
os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'config.settings')

# Инициализируем Django ASGI-приложение
django_asgi_app = get_asgi_application()

# Импортируем Channels и маршрутизацию
from channels.routing import ProtocolTypeRouter

# Маршрутизация протоколов
# HTTP — стандартные запросы, WebSocket — для real-time (добавим позже)
application = ProtocolTypeRouter({
    'http': django_asgi_app,
    # 'websocket': ... # Добавим на Этапе 3
})