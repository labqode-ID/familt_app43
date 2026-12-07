# families/middleware.py
# JWT-аутентификация для WebSocket.

from urllib.parse import parse_qs
from channels.middleware import BaseMiddleware
from channels.db import database_sync_to_async
from django.contrib.auth.models import AnonymousUser
from rest_framework_simplejwt.tokens import AccessToken

@database_sync_to_async
def get_user(user_id):
    from accounts.models import User
    try:
        return User.objects.get(id=user_id)
    except User.DoesNotExist:
        return AnonymousUser()

class JWTAuthMiddleware(BaseMiddleware):
    """
    Достаёт токен из query-строки (?token=...) и кладёт пользователя в scope.
    """
    async def __call__(self, scope, receive, send):
        query = parse_qs(scope["query_string"].decode())
        token = query.get("token", [None])[0]
        scope["user"] = AnonymousUser()
        
        if token:
            try:
                access = AccessToken(token) # валидация и декод
                scope["user"] = await get_user(access["user_id"])
            except Exception:
                pass # остаётся AnonymousUser, consumer закроет соединение
                
        return await super().__call__(scope, receive, send)