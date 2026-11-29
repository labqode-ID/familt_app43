# config/routing.py
# Маршрутизация для WebSocket-соединений

from django.urls import re_path
from families import consumers  # Импортируем consumer, который мы создадим на следующем шаге

websocket_urlpatterns = [
    # Шпаргалка: re_path используется, так как path не поддерживает динамические параметры в Channels так же гибко.
    # family_id будет UUID семьи.
    re_path(r'ws/families/(?P<family_id>[\w-]+)/chat/$', consumers.FamilyChatConsumer.as_asgi()),
]