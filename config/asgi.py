# config/asgi.py
# ASGI-конфигурация для Django Channels (WebSocket)

import os
from django.core.asgi import get_asgi_application

# 1. Устанавливаем переменную окружения
os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'config.settings')

# 2. Инициализируем Django
django_asgi_app = get_asgi_application()

# 3. Импортируем Channels и наши маршруты
from channels.routing import ProtocolTypeRouter, URLRouter
from config import routing

# 4. Собираем приложение БЕЗ AuthMiddlewareStack
# Шпаргалка: Мы сами аутентифицируем пользователя в consumers.py через JWT-токен из URL
application = ProtocolTypeRouter({
    "http": django_asgi_app,
    "websocket": URLRouter(
        routing.websocket_urlpatterns
    ),
})