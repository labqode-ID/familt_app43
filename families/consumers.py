# families/consumers.py
# Шпаргалка: WebSocket обработчик для семейного чата с поддержкой JWT

import json
from channels.generic.websocket import AsyncJsonWebsocketConsumer
from channels.db import database_sync_to_async
from .models import Family, Membership, ChatMessage
from django.contrib.auth import get_user_model
from rest_framework_simplejwt.tokens import AccessToken
from rest_framework_simplejwt.exceptions import TokenError

User = get_user_model()

class FamilyChatConsumer(AsyncJsonWebsocketConsumer):
    """Обрабатывает подключения, сообщения и отключения в чате семьи"""

    async def connect(self):
        self.family_id = self.scope['url_route']['kwargs']['family_id']
        self.group_name = f'family_chat_{self.family_id}'
        
        # Шпаргалка: Извлекаем токен из query-строки (например, ?token=eyJ...)
        query_string = self.scope['query_string'].decode('utf-8')
        token = None
        for param in query_string.split('&'):
            if param.startswith('token='):
                token = param.split('=')[1]
                break
        
        # Аутентифицируем пользователя по токену
        self.user = await self.get_user_from_token(token)
        
        if not self.user or self.user.is_anonymous:
            await self.close() # Отклоняем подключение без валидного токена
            return

        # Проверяем, состоит ли пользователь в этой семье
        is_member = await self.check_membership()
        if not is_member:
            await self.close()
            return

        # Подключаемся к группе чата этой семьи (Redis управляет группами)
        await self.channel_layer.group_add(self.group_name, self.channel_name)
        await self.accept()

    async def disconnect(self, close_code):
        # Отключаемся от группы при разрыве соединения
        await self.channel_layer.group_discard(self.group_name, self.channel_name)

    async def receive_json(self, content, **kwargs):
        """Шпаргалка: Получение сообщения от клиента"""
        message_type = content.get('type', 'text')
        text_content = content.get('content', '')

        if not text_content and message_type == 'text':
            return

        # Сохраняем сообщение в БД
        saved_message = await self.save_message(text_content, message_type)

        # Рассылаем сообщение ВСЕМ в группе (включая отправителя)
        await self.channel_layer.group_send(
            self.group_name,
            {
                'type': 'chat_message',
                'message': {
                    'id': str(saved_message.id),
                    'sender_id': str(saved_message.sender.id),
                    'sender_name': saved_message.sender.first_name or saved_message.sender.email.split('@')[0],
                    'content': saved_message.content,
                    'message_type': saved_message.message_type,
                    'created_at': saved_message.created_at.isoformat(),
                }
            }
        )

    async def chat_message(self, event):
        """Шпаргалка: Отправка полученного сообщения клиенту через WebSocket"""
        await self.send_json(event['message'])

    # --- Синхронные методы для работы с БД ---

    @database_sync_to_async
    def get_user_from_token(self, token):
        if not token:
            return None
        try:
            access_token = AccessToken(token)
            user_id = access_token['user_id']
            return User.objects.get(id=user_id)
        except (TokenError, User.DoesNotExist):
            return None

    @database_sync_to_async
    def check_membership(self):
        return Membership.objects.filter(
            user=self.user, family_id=self.family_id, is_active=True
        ).exists()

    @database_sync_to_async
    def save_message(self, content, message_type):
        family = Family.objects.get(id=self.family_id)
        return ChatMessage.objects.create(
            family=family,
            sender=self.user,
            content=content,
            message_type=message_type
        )