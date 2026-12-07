# families/consumers.py
# Шпаргалка: WebSocket обработчик для семейного чата.
# ИСПРАВЛЕНО:
# 1. В sync_to_async методах получаем объекты заново по ID
# 2. При подключении — авто-прочтение всех непрочитанных сообщений
# 3. Логирование для отладки
# 4. Явная конвертация UUID
# 5. ФИКС: get_unread_message_ids теперь ищет НЕПРОЧИТАННЫЕ (exclude read_by)
# 6. ФИКС: отправитель сразу попадает в read_by своего сообщения
# 7. ФИКС: авто-прочтение шлётся батчем, а не по одному событию
# 8. ФИКС: в chat_message отдаём актуальный read_by_user_ids
# 9. НОВОЕ: temp_id из клиента возвращается в эхе — оптимистичная отправка
# 10. НОВОЕ: ЛИЧНЫЕ СООБЩЕНИЯ (ЛС)
#     - Каждый пользователь подписан на user_<user_id>
#     - ЛС шлётся только в user_<sender_id> и user_<recipient_id>
#     - Семья ЛС не получает

import json
import logging
from channels.generic.websocket import AsyncJsonWebsocketConsumer
from channels.db import database_sync_to_async
from .models import Family, Membership, ChatMessage
from django.contrib.auth import get_user_model
from rest_framework_simplejwt.tokens import AccessToken
from rest_framework_simplejwt.exceptions import TokenError

logger = logging.getLogger(__name__)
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

        self.user_id = await self.get_user_id_from_token(token)

        if not self.user_id:
            logger.warning(f'Неверный токен, закрываем соединение')
            await self.close()
            return

        is_member = await self.check_membership()
        if not is_member:
            logger.warning(f'Пользователь {self.user_id} не состоит в семье {self.family_id}')
            await self.close()
            return

        # Подписка на группу семьи (общие сообщения, статусы, typing)
        await self.channel_layer.group_add(self.group_name, self.channel_name)
        # НОВОЕ: подписка на личную группу пользователя (для ЛС)
        self.user_group_name = f'user_{self.user_id}'
        await self.channel_layer.group_add(self.user_group_name, self.channel_name)

        await self.accept()
        logger.info(f'Пользователь {self.user_id} подключился к семье {self.family_id} (личная группа: {self.user_group_name})')

        await self.set_online_status()

        # При подключении — авто-прочтение всех непрочитанных сообщений
        await self.mark_all_unread_as_read()

    async def disconnect(self, close_code):
        await self.channel_layer.group_discard(self.group_name, self.channel_name)
        # НОВОЕ: отписка от личной группы
        if hasattr(self, 'user_group_name'):
            await self.channel_layer.group_discard(self.user_group_name, self.channel_name)
        if hasattr(self, 'user_id') and self.user_id:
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

        if message_type == 'read':
            message_id = content.get('message_id')
            if message_id:
                await self.mark_as_read(message_id)
            return

        text_content = content.get('content', '')
        if not text_content and message_type == 'text':
            return

        # temp_id от клиента — вернём его в эхе для оптимистичной отправки
        temp_id = content.get('temp_id')
        # НОВОЕ: recipient_id — если передан, это ЛС
        recipient_id = content.get('recipient_id')
        is_private = bool(recipient_id)

        saved_message = await self.save_message(
            text_content, message_type,
            is_private=is_private,
            recipient_id=recipient_id,
        )

        payload = {
            'type': 'chat_message',
            'message': {
                'id': str(saved_message.id),
                'sender_id': str(saved_message.sender_id),
                'sender_name': saved_message.sender_name,
                'content': saved_message.content,
                'message_type': saved_message.message_type,
                'created_at': saved_message.created_at.isoformat(),
                'read_by_user_ids': [str(saved_message.sender_id)],
                'temp_id': temp_id,
                'is_private': saved_message.is_private,
                'recipient': str(saved_message.recipient_id) if saved_message.recipient_id else None,
                'recipient_name': saved_message.recipient_name,
            }
        }

        if is_private:
            # НОВОЕ: ЛС — шлём только отправителю и получателю
            await self.channel_layer.group_send(
                f'user_{self.user_id}',
                payload
            )
            if recipient_id and str(recipient_id) != str(self.user_id):
                await self.channel_layer.group_send(
                    f'user_{recipient_id}',
                    payload
                )
        else:
            # Общее сообщение — всей семье (как раньше)
            await self.channel_layer.group_send(
                self.group_name,
                payload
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

    async def messages_read_bulk(self, event):
        await self.send_json({
            'type': 'read_update_bulk',
            'message_ids': event['message_ids'],
            'user_id': event['user_id']
        })

    async def set_online_status(self):
        await self.update_membership_status('online')

    async def set_offline_status(self):
        await self.update_membership_status('offline')

    async def update_status(self, new_status):
        await self.update_membership_status(new_status)

    async def update_membership_status(self, new_status):
        await self._update_membership_status_sync(self.user_id, self.family_id, new_status)
        await self.notify_status_change(new_status)

    async def notify_status_change(self, new_status):
        await self.channel_layer.group_send(
            self.group_name,
            {
                'type': 'user_status_changed',
                'user_id': str(self.user_id),
                'status': new_status
            }
        )

    async def notify_typing_start(self):
        user_name = await self.get_user_name()
        await self.channel_layer.group_send(
            self.group_name,
            {
                'type': 'typing_start',
                'user_id': str(self.user_id),
                'user_name': user_name
            }
        )

    async def notify_typing_stop(self):
        user_name = await self.get_user_name()
        await self.channel_layer.group_send(
            self.group_name,
            {
                'type': 'typing_stop',
                'user_id': str(self.user_id),
                'user_name': user_name
            }
        )

    async def mark_as_read(self, message_id):
        logger.info(f'mark_as_read: message={message_id}, user={self.user_id}')
        success = await self._mark_as_read_sync(message_id, self.user_id)
        if success:
            logger.info(f'mark_as_read успешно, рассылаем read_update')
            # Для ЛС read_update шлём только отправителю (через личную группу)
            msg_info = await self._get_message_info_sync(message_id)
            if msg_info and msg_info['is_private'] and msg_info['sender_id']:
                await self.channel_layer.group_send(
                    f"user_{msg_info['sender_id']}",
                    {
                        'type': 'message_read',
                        'message_id': str(message_id),
                        'user_id': str(self.user_id)
                    }
                )
            else:
                # Общее сообщение — всей семье (как раньше)
                await self.channel_layer.group_send(
                    self.group_name,
                    {
                        'type': 'message_read',
                        'message_id': str(message_id),
                        'user_id': str(self.user_id)
                    }
                )
        else:
            logger.warning(f'mark_as_read не удался для message={message_id}')

    # При подключении — пометить все непрочитанные как прочитанные (батчем)
    async def mark_all_unread_as_read(self):
        unread_ids = await self.get_unread_message_ids()
        logger.info(f'Авто-прочтение: {len(unread_ids)} непрочитанных сообщений для пользователя {self.user_id}')
        if not unread_ids:
            return

        str_ids = [str(msg_id) for msg_id in unread_ids]
        await self._mark_many_as_read_sync(str_ids, self.user_id)

        # Одно событие вместо N (для общих сообщений — в группу семьи)
        await self.channel_layer.group_send(
            self.group_name,
            {
                'type': 'messages_read_bulk',
                'message_ids': str_ids,
                'user_id': str(self.user_id),
            }
        )

    # ==========================================
    # Синхронные методы (database_sync_to_async)
    # ВСЕГДА получаем объекты заново по ID, не используем self.user
    # ==========================================

    @database_sync_to_async
    def get_user_id_from_token(self, token):
        if not token:
            return None
        try:
            access_token = AccessToken(token)
            return str(access_token['user_id'])
        except (TokenError, KeyError):
            return None

    @database_sync_to_async
    def check_membership(self):
        return Membership.objects.filter(
            user_id=self.user_id, family_id=self.family_id, is_active=True
        ).exists()

    @database_sync_to_async
    def get_user_name(self):
        try:
            user = User.objects.get(id=self.user_id)
            return user.first_name or user.email.split('@')[0]
        except User.DoesNotExist:
            return 'Неизвестно'

    @database_sync_to_async
    def _update_membership_status_sync(self, user_id, family_id, new_status):
        membership = Membership.objects.filter(
            user_id=user_id, family_id=family_id
        ).first()
        if membership:
            membership.status = new_status
            membership.save(update_fields=['status', 'last_seen'])

    @database_sync_to_async
    def _mark_as_read_sync(self, message_id, user_id):
        try:
            message = ChatMessage.objects.get(id=message_id)
            user = User.objects.get(id=user_id)
            message.read_by.add(user)
            logger.info(f'Сообщение {message_id} помечено как прочитанное пользователем {user_id}')
            return True
        except (ChatMessage.DoesNotExist, User.DoesNotExist) as e:
            logger.error(f'Ошибка mark_as_read: {e}')
            return False
        except Exception as e:
            logger.error(f'Неожиданная ошибка mark_as_read: {e}')
            return False

    @database_sync_to_async
    def _get_message_info_sync(self, message_id):
        """Шпаргалка: Возвращает is_private и sender_id сообщения (для маршрутизации read_update)."""
        try:
            msg = ChatMessage.objects.get(id=message_id)
            return {
                'is_private': msg.is_private,
                'sender_id': str(msg.sender_id),
            }
        except ChatMessage.DoesNotExist:
            return None

    @database_sync_to_async
    def _mark_many_as_read_sync(self, message_ids, user_id):
        """Батч-прочтение: один запрос вместо N."""
        try:
            user = User.objects.get(id=user_id)
            messages = ChatMessage.objects.filter(id__in=message_ids)
            for msg in messages:
                msg.read_by.add(user)
            logger.info(f'Батч-прочтение: {len(message_ids)} сообщений пользователем {user_id}')
            return True
        except User.DoesNotExist as e:
            logger.error(f'Ошибка батч-прочтения (пользователь): {e}')
            return False
        except Exception as e:
            logger.error(f'Неожиданная ошибка батч-прочтения: {e}')
            return False

    @database_sync_to_async
    def get_unread_message_ids(self):
        """ФИКС: получаем именно НЕПРОЧИТАННЫЕ сообщения (исключаем read_by).
        НОВОЕ: учитываем ЛС — видим только общие + свои."""
        from django.db.models import Q
        return list(
            ChatMessage.objects.filter(
                family_id=self.family_id,
            ).filter(
                Q(is_private=False) |
                Q(is_private=True, sender_id=self.user_id) |
                Q(is_private=True, recipient_id=self.user_id)
            ).exclude(
                sender_id=self.user_id
            ).exclude(
                read_by__id=self.user_id
            ).values_list('id', flat=True)
        )

    @database_sync_to_async
    def save_message(self, content, message_type, is_private=False, recipient_id=None):
        """Шпаргалка: Возвращаем namedtuple-подобный объект с нужными полями.
        НОВОЕ: поддержка ЛС — is_private и recipient."""
        from types import SimpleNamespace
        family = Family.objects.get(id=self.family_id)
        user = User.objects.get(id=self.user_id)

        recipient = None
        recipient_name = None
        if is_private and recipient_id:
            try:
                recipient = User.objects.get(id=recipient_id)
                recipient_name = recipient.first_name or recipient.email.split('@')[0]
            except User.DoesNotExist:
                logger.warning(f'Получатель {recipient_id} не найден, сохраняем как общее')
                is_private = False

        msg = ChatMessage.objects.create(
            family=family,
            sender=user,
            content=content,
            message_type=message_type,
            is_private=is_private,
            recipient=recipient,
        )
        # ФИКС: отправитель сразу прочитал своё сообщение
        msg.read_by.add(user)
        return SimpleNamespace(
            id=msg.id,
            sender_id=user.id,
            sender_name=user.first_name or user.email.split('@')[0],
            content=msg.content,
            message_type=msg.message_type,
            created_at=msg.created_at,
            is_private=msg.is_private,
            recipient_id=recipient.id if recipient else None,
            recipient_name=recipient_name,
        )