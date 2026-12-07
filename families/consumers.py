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

import json
import logging
from channels.generic.websocket import AsyncJsonWebsocketConsumer
from channels.db import database_sync_to_async
from .models import Family, Membership, ChatMessage, Call, Location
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

        await self.channel_layer.group_add(self.group_name, self.channel_name)
        # НОВОЕ: персональная группа — для ЛС, сигналинга звонков и локаций
        self.personal_group = f'family_{self.family_id}_user_{self.user_id}'
        await self.channel_layer.group_add(self.personal_group, self.channel_name)
        await self.accept()
        logger.info(f'Пользователь {self.user_id} подключился к семье {self.family_id}')

        await self.set_online_status()

        # При подключении — авто-прочтение всех непрочитанных сообщений
        await self.mark_all_unread_as_read()

    async def disconnect(self, close_code):
        await self.channel_layer.group_discard(self.group_name, self.channel_name)
        if hasattr(self, 'personal_group'):
            await self.channel_layer.group_discard(self.personal_group, self.channel_name)
        if hasattr(self, 'user_id') and self.user_id:
            await self.set_offline_status()
            await self.notify_typing_stop()

    async def receive_json(self, content, **kwargs):
        # Шпаргалка: поддерживаем два стиля протокола:
        # 1) старый: {'type': 'typing_start'|'read'|'status_change'|...}
        # 2) спецификация: {'action': 'send'|'typing'|'read'|'status'|
        #                   'call_offer'|'call_answer'|'call_reject'|'call_end'|
        #                   'call_ice'|'location_update'}
        action = content.get('action')

        # === ЗВОНКИ (WebRTC сигналинг через WebSocket) ===
        if action in ('call_offer', 'call_answer', 'call_ice', 'call_reject', 'call_end'):
            await self.handle_call_signal(action, content)
            return

        # === ГЕОЛОКАЦИЯ: location_update (клиент -> сервер -> группа семьи) ===
        if action == 'location_update':
            await self.handle_location_update(content)
            return

        # === ОТПРАВКА СООБЩЕНИЯ (общий чат или ЛС) ===
        if action == 'send':
            await self.handle_send_message(content)
            return

        message_type = content.get('type', 'text')

        # action-стиль для typing / read / status
        if action == 'typing':
            if content.get('is_typing'):
                await self.notify_typing_start()
            else:
                await self.notify_typing_stop()
            return
        if action == 'read':
            message_id = content.get('message_id')
            if message_id:
                await self.mark_as_read(message_id)
            return
        if action == 'status':
            new_status = content.get('status')
            if new_status in ['online', 'offline', 'dnd']:
                await self.update_status(new_status)
            return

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

        saved_message = await self.save_message(text_content, message_type)

        # Отправитель сразу считается прочитавшим своё сообщение
        await self.channel_layer.group_send(
            self.group_name,
            {
                'type': 'chat_message',
                'message': {
                    'id': str(saved_message.id),
                    'sender_id': str(saved_message.sender_id),
                    'sender_name': saved_message.sender_name,
                    'content': saved_message.content,
                    'message_type': saved_message.message_type,
                    'created_at': saved_message.created_at.isoformat(),
                    'read_by_user_ids': [str(saved_message.sender_id)],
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

        # Одно событие вместо N
        await self.channel_layer.group_send(
            self.group_name,
            {
                'type': 'messages_read_bulk',
                'message_ids': str_ids,
                'user_id': str(self.user_id),
            }
        )

    # ==========================================
    # НОВОЕ: ЛС, звонки (WebRTC сигналинг), геолокация
    # ==========================================

    async def handle_send_message(self, content):
        """Отправка сообщения: общий чат (recipient=null) или ЛС (recipient=user_id)."""
        text = content.get('content') or content.get('text') or ''
        recipient_id = content.get('recipient')  # null/пусто => общее сообщение
        temp_id = content.get('temp_id')          # для оптимистичной отправки на клиенте
        message_type = content.get('message_type', 'text')
        if not text and message_type == 'text':
            return

        saved = await self.save_message_full(text, message_type, recipient_id)

        payload = {
            'type': 'chat_message',
            'temp_id': temp_id,
            'message': {
                'id': str(saved.id),
                'sender_id': str(saved.sender_id),
                'sender_name': saved.sender_name,
                'recipient': str(saved.recipient_id) if saved.recipient_id else None,
                'content': saved.content,
                'message_type': saved.message_type,
                'file_url': saved.file_url,
                'created_at': saved.created_at.isoformat(),
                'read_by_user_ids': [str(saved.sender_id)],
            }
        }
        if recipient_id:
            # ЛС: доставляем ТОЛЬКО в персональную группу получателя
            await self.channel_layer.group_send(
                f'family_{self.family_id}_user_{recipient_id}', payload)
        else:
            # Общий чат: вся семья
            await self.channel_layer.group_send(self.group_name, payload)

    async def handle_call_signal(self, action, content):
        """
        Шпаргалка: WebRTC сигналинг через WebSocket.
        call_offer  -> пересылается callee + создаётся запись Call(status=ringing)
        call_answer -> пересылается caller, Call.status=accepted, started_at=now
        call_ice    -> прозрачная пересылка ICE-кандидатов между участниками
        call_reject -> пересылается caller, Call.status=rejected
        call_end    -> пересылается собеседнику, Call.status=ended, ended_at=now
        """
        callee_id = content.get('callee') or content.get('to')
        call_id = content.get('call_id')

        if action == 'call_offer':
            if not callee_id:
                return
            real_call_id = await self._create_call_sync(callee_id, content.get('call_type', 'audio'))
            await self.channel_layer.group_send(
                f'family_{self.family_id}_user_{callee_id}',
                {
                    'type': 'incoming_call',
                    'payload': {
                        'action': 'call_offer',
                        'call_id': str(real_call_id),
                        'caller': str(self.user_id),
                        'caller_name': await self.get_user_name(),
                        'call_type': content.get('call_type', 'audio'),
                        'sdp': content.get('sdp'),
                    }
                }
            )
            return

        # Для остальных действий определяем собеседника по записи звонка
        peer_id = await self._get_call_peer_sync(call_id)
        if not peer_id:
            return
        peer_group = f'family_{self.family_id}_user_{peer_id}'

        if action == 'call_answer':
            await self._update_call_status_sync(call_id, 'accepted', started=True)
        elif action == 'call_reject':
            await self._update_call_status_sync(call_id, 'rejected')
        elif action == 'call_end':
            # Если callee не ответил — это missed; если отвечал — ended
            status_new = await self._finalize_call_sync(call_id)
            if status_new == 'missed':
                # additional notify already covered by peer forwarding below
                pass

        await self.channel_layer.group_send(
            peer_group,
            {
                'type': 'call_signal',
                'payload': {
                    'action': action,
                    'call_id': call_id,
                    'from': str(self.user_id),
                    'sdp': content.get('sdp'),
                    'candidate': content.get('candidate'),
                }
            }
        )

    async def handle_location_update(self, content):
        """location_update: сохраняем координаты и рассылаем всей семье."""
        lat = content.get('lat')
        lng = content.get('lng')
        if lat is None or lng is None:
            return
        is_sharing = bool(content.get('is_sharing', True))
        outside = await self._save_location_sync(float(lat), float(lng), is_sharing)

        # Рассылаем позицию в группу семьи (вкладка «Карта» обновляется в реальном времени)
        await self.channel_layer.group_send(
            self.group_name,
            {
                'type': 'location_update_broadcast',
                'payload': {
                    'action': 'location_update',
                    'user_id': str(self.user_id),
                    'user_name': await self.get_user_name(),
                    'lat': float(lat),
                    'lng': float(lng),
                    'is_sharing': is_sharing,
                    'outside_geofence': outside,
                }
            }
        )

    # --- Обработчики событий channel_layer (имена type с подчёркиваниями) ---

    async def incoming_call(self, event):
        """Входящий звонок: отправляем уведомление callee."""
        await self.send_json(event['payload'])

    async def call_signal(self, event):
        """Прозрачная пересылка сигналинга (answer/ice/reject/end)."""
        await self.send_json(event['payload'])

    async def location_update_broadcast(self, event):
        """Рассылка геопозиции участника семье."""
        await self.send_json(event['payload'])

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
        """ФИКС: получаем именно НЕПРОЧИТАННЫЕ сообщения (исключаем read_by)."""
        return list(
            ChatMessage.objects.filter(
                family_id=self.family_id,
            ).exclude(
                sender_id=self.user_id
            ).exclude(
                read_by__id=self.user_id
            ).values_list('id', flat=True)
        )

    @database_sync_to_async
    def save_message(self, content, message_type):
        from types import SimpleNamespace
        family = Family.objects.get(id=self.family_id)
        user = User.objects.get(id=self.user_id)
        msg = ChatMessage.objects.create(
            family=family,
            sender=user,
            content=content,
            message_type=message_type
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
        )
    # ==========================================
    # НОВЫЕ sync-методы БД (звонки, ЛС, геолокация)
    # ==========================================

    @database_sync_to_async
    def _create_call_sync(self, callee_id, call_type):
        """Создаёт запись звонка (status=ringing). Возвращает id звонка."""
        family = Family.objects.get(id=self.family_id)
        caller = User.objects.get(id=self.user_id)
        try:
            callee = User.objects.get(id=callee_id)
        except User.DoesNotExist:
            return None
        call = Call.objects.create(family=family, caller=caller, callee=callee,
                                   type=call_type, status='ringing')
        return call.id

    @database_sync_to_async
    def _get_call_peer_sync(self, call_id):
        """Возвращает id собеседника по звонку (для пересылки сигналинга)."""
        from django.utils import timezone
        if not call_id:
            return None
        call = Call.objects.filter(id=call_id).first()
        if not call:
            return None
        user_id = str(self.user_id)
        if str(call.caller_id) == user_id:
            return str(call.callee_id)
        if str(call.callee_id) == user_id:
            return str(call.caller_id)
        return None

    @database_sync_to_async
    def _update_call_status_sync(self, call_id, new_status, started=False):
        """Обновляет статус звонка; started=True фиксирует начало разговора."""
        if not call_id:
            return
        call = Call.objects.filter(id=call_id).first()
        if not call:
            return
        call.status = new_status
        if started:
            from django.utils import timezone
            call.started_at = timezone.now()
        call.save()

    @database_sync_to_async
    def _finalize_call_sync(self, call_id):
        """
        Завершение звонка: если разговор начинался -> ended (+duration),
        иначе callee не ответил -> missed.
        """
        from django.utils import timezone
        if not call_id:
            return None
        call = Call.objects.filter(id=call_id).first()
        if not call:
            return None
        if call.started_at:
            call.status = 'ended'
        else:
            call.status = 'missed'
        call.ended_at = timezone.now()
        call.save()
        return call.status

    @database_sync_to_async
    def _save_location_sync(self, lat, lng, is_sharing):
        """Сохраняет/обновляет Location пользователя; возвращает флаг вне geofence."""
        family = Family.objects.get(id=self.family_id)
        user = User.objects.get(id=self.user_id)
        loc, _ = Location.objects.update_or_create(
            user=user,
            defaults={'family': family, 'lat': lat, 'lng': lng, 'is_sharing': is_sharing},
        )
        outside = False
        # Простая проверка радиуса безопасности (евклидова аппроксимация в градусах)
        if loc.home_lat is not None and loc.geofence_radius_m:
            import math
            dist_m = math.hypot((loc.lat - loc.home_lat) * 111320,
                                (loc.lng - loc.home_lng) * 111320 * math.cos(math.radians(loc.lat)))
            outside = dist_m > loc.geofence_radius_m
            if outside != loc.outside_geofence:
                loc.outside_geofence = outside
                loc.save(update_fields=['outside_geofence'])
        return outside

    @database_sync_to_async
    def save_message_full(self, content, message_type, recipient_id):
        """Сохранение сообщения с поддержкой ЛС (recipient) и медиа (file_url)."""
        from types import SimpleNamespace
        family = Family.objects.get(id=self.family_id)
        user = User.objects.get(id=self.user_id)
        recipient = None
        if recipient_id:
            recipient = User.objects.filter(id=recipient_id).first()
        msg = ChatMessage.objects.create(
            family=family, sender=user, recipient=recipient,
            content=content, message_type=message_type,
        )
        msg.read_by.add(user)  # отправитель сразу прочитал
        return SimpleNamespace(
            id=msg.id,
            sender_id=user.id,
            sender_name=user.first_name or user.email.split('@')[0],
            recipient_id=recipient.id if recipient else None,
            content=msg.content,
            message_type=msg.message_type,
            file_url=msg.file.url if msg.file else None,
            created_at=msg.created_at,
        )
