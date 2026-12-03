# families/consumers.py
# Шпаргалка: WebSocket обработчик для семейного чата.
# ИСПРАВЛЕНО: read_by.add() обёрнут в sync_to_async

import json
from channels.generic.websocket import AsyncJsonWebsocketConsumer
from channels.db import database_sync_to_async
from .models import Family, Membership, ChatMessage
from django.contrib.auth import get_user_model
from rest_framework_simplejwt.tokens import AccessToken
from rest_framework_simplejwt.exceptions import TokenError

User = get_user_model()


class FamilyChatConsumer(AsyncJsonWebsocketConsumer):

    async def connect(self):
        self.family_id = self.scope['url_route']['kwargs']['family_id']
        self.group_name = f'family_chat_{self.family_id}'
        
        query_string = self.scope['query_string'].decode('utf-8')
        token = None
        for param in query_string.split('&'):
            if param.startswith('token='):
                token = param.split('=')[1]
                break
        
        self.user = await self.get_user_from_token(token)
        
        if not self.user or self.user.is_anonymous:
            await self.close()
            return

        is_member = await self.check_membership()
        if not is_member:
            await self.close()
            return

        await self.channel_layer.group_add(self.group_name, self.channel_name)
        await self.accept()

        await self.set_online_status()

    async def disconnect(self, close_code):
        await self.channel_layer.group_discard(self.group_name, self.channel_name)
        if hasattr(self, 'user') and self.user:
            await self.set_offline_status()
            await self.notify_typing_stop()

    async def receive_json(self, content, **kwargs):
        message_type = content.get('type', 'text')
        
        if message_type == 'status_change':
            new_status = content.get('status')
            if new_status in ['online', 'offline', 'dnd']:
                await self.update_status(new_status)
            return

        if message_type == 'typing_start':
            await self.notify_typing_start()
            return

        if message_type == 'typing_stop':
            await self.notify_typing_stop()
            return

        # Шпаргалка: Обработка read — теперь через sync_to_async
        if message_type == 'read':
            message_id = content.get('message_id')
            if message_id:
                await self.mark_as_read(message_id)
            return

        text_content = content.get('content', '')
        if not text_content and message_type == 'text':
            return

        saved_message = await self.save_message(text_content, message_type)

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
                    'read_by_user_ids': [],
                }
            }
        )

    async def chat_message(self, event):
        await self.send_json(event['message'])

    async def user_status_changed(self, event):
        await self.send_json({
            'type': 'status_update',
            'user_id': event['user_id'],
            'status': event['status']
        })

    async def typing_start(self, event):
        await self.send_json({
            'type': 'typing_update',
            'user_id': event['user_id'],
            'user_name': event['user_name'],
            'is_typing': True
        })

    async def typing_stop(self, event):
        await self.send_json({
            'type': 'typing_update',
            'user_id': event['user_id'],
            'user_name': event['user_name'],
            'is_typing': False
        })

    async def message_read(self, event):
        await self.send_json({
            'type': 'read_update',
            'message_id': event['message_id'],
            'user_id': event['user_id']
        })

    async def set_online_status(self):
        membership = await self.get_membership()
        if membership:
            membership.status = 'online'
            await self.save_membership(membership)
            await self.notify_status_change('online')

    async def set_offline_status(self):
        membership = await self.get_membership()
        if membership:
            membership.status = 'offline'
            await self.save_membership(membership)
            await self.notify_status_change('offline')

    async def update_status(self, new_status):
        membership = await self.get_membership()
        if membership:
            membership.status = new_status
            await self.save_membership(membership)
            await self.notify_status_change(new_status)

    async def notify_status_change(self, new_status):
        await self.channel_layer.group_send(
            self.group_name,
            {
                'type': 'user_status_changed',
                'user_id': str(self.user.id),
                'status': new_status
            }
        )

    async def notify_typing_start(self):
        user_name = self.user.first_name or self.user.email.split('@')[0]
        await self.channel_layer.group_send(
            self.group_name,
            {
                'type': 'typing_start',
                'user_id': str(self.user.id),
                'user_name': user_name
            }
        )

    async def notify_typing_stop(self):
        user_name = self.user.first_name or self.user.email.split('@')[0]
        await self.channel_layer.group_send(
            self.group_name,
            {
                'type': 'typing_stop',
                'user_id': str(self.user.id),
                'user_name': user_name
            }
        )

    # Шпаргалка: ИСПРАВЛЕНО — read_by.add() обёрнут в sync_to_async
    async def mark_as_read(self, message_id):
        success = await self.mark_as_read_sync(message_id)
        if success:
            await self.channel_layer.group_send(
                self.group_name,
                {
                    'type': 'message_read',
                    'message_id': message_id,
                    'user_id': str(self.user.id)
                }
            )

    @database_sync_to_async
    def mark_as_read_sync(self, message_id):
        """Шпаргалка: Синхронный метод для ManyToMany add()"""
        try:
            message = ChatMessage.objects.get(id=message_id)
            message.read_by.add(self.user)
            return True
        except ChatMessage.DoesNotExist:
            return False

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
    def get_membership(self):
        return Membership.objects.filter(
            user=self.user, family_id=self.family_id
        ).first()

    @database_sync_to_async
    def save_membership(self, membership):
        membership.save(update_fields=['status', 'last_seen'])

    @database_sync_to_async
    def save_message(self, content, message_type):
        family = Family.objects.get(id=self.family_id)
        return ChatMessage.objects.create(
            family=family,
            sender=self.user,
            content=content,
            message_type=message_type
        )

    @database_sync_to_async
    def get_message(self, message_id):
        try:
            return ChatMessage.objects.get(id=message_id)
        except ChatMessage.DoesNotExist:
            return None