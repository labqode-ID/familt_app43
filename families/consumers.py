# families/consumers.py
# WebSocket обработчик (чат, статусы, геолокация, WebRTC).
# Включает защиту от отправки чужим, безопасный парсинг и исправление UUID.

import json
import logging
from channels.generic.websocket import AsyncWebsocketConsumer
from channels.db import database_sync_to_async
from django.utils import timezone
from urllib.parse import parse_qs
from rest_framework_simplejwt.tokens import AccessToken
from rest_framework_simplejwt.exceptions import TokenError

from .models import ChatMessage, Membership, Call, Location
from django.contrib.auth import get_user_model

logger = logging.getLogger(__name__)
User = get_user_model()


class FamilyChatConsumer(AsyncWebsocketConsumer):
    async def connect(self):
        self.family_id = self.scope["url_route"]["kwargs"]["family_id"]
        
        query = parse_qs(self.scope["query_string"].decode())
        token = query.get("token", [None])[0]
        self.user = await self._auth(token)

        if not self.user or not await self._is_member():
            await self.close()
            return

        self.family_group = f"family_{self.family_id}"
        self.user_group = f"family_{self.family_id}_user_{self.user.id}"

        await self.channel_layer.group_add(self.family_group, self.channel_name)
        await self.channel_layer.group_add(self.user_group, self.channel_name)
        await self.accept()

        await self._set_status("online")
        await self._broadcast_presence("online")

    async def disconnect(self, close_code):
        if hasattr(self, "family_group"):
            await self.channel_layer.group_discard(self.family_group, self.channel_name)
            await self.channel_layer.group_discard(self.user_group, self.channel_name)
            await self._set_status("offline")
            await self._broadcast_presence("offline")

    async def receive(self, text_data):
        try:
            data = json.loads(text_data)
        except (TypeError, ValueError):
            return
        if not isinstance(data, dict):
            return
        
        action = data.get("action")
        if action == "send":
            await self._on_send(data)
        elif action == "typing":
            recipient = data.get("recipient")
            if recipient and not await self._same_family(recipient):
                return
            await self._route({
                "type": "chat.typing",
                "user": str(self.user.id),
                "username": self._display_name(),
                "recipient": str(recipient) if recipient else None,
            }, recipient)
        elif action == "read":
            await self._on_read(data.get("sender"))
        elif action == "status" and data.get("value") in ("online", "dnd"):
            await self._set_status(data["value"])
            await self._broadcast_presence(data["value"])
        elif action == "location_update":
            await self._on_location(data)
        elif action == "call_offer":
            await self._on_call_offer(data)
        elif action == "call_answer":
            await self._on_call_answer(data)
        elif action == "call_ice":
            await self._on_call_ice(data)
        elif action == "call_end":
            await self._on_call_end(data)

    def _display_name(self):
        if self.user.first_name:
            return self.user.first_name
        return (self.user.email or str(self.user.id)).split("@")[0]

    # ==========================================
    # ЧАТ
    # ==========================================
    async def _on_send(self, data):
        text = (data.get("text") or "").strip()
        recipient_id = data.get("recipient")
        temp_id = data.get("tempId")

        if not text:
            return
        if recipient_id and not await self._same_family(recipient_id):
            return

        msg = await self._save_message(text, recipient_id)
        payload = {"type": "chat.message", "message": msg, "tempId": temp_id}

        if recipient_id:
            await self.channel_layer.group_send(f"family_{self.family_id}_user_{int(recipient_id)}", payload)
            await self.channel_layer.group_send(self.user_group, payload)
        else:
            await self.channel_layer.group_send(self.family_group, payload)

    async def _on_read(self, sender_id):
        if not sender_id or not await self._same_family(sender_id):
            return
        ids = await self._mark_read(sender_id)
        if ids:
            payload = {"type": "chat.read", "reader_id": str(self.user.id), "message_ids": ids}
            await self.channel_layer.group_send(f"family_{self.family_id}_user_{int(sender_id)}", payload)

    async def _route(self, payload, recipient_id):
        if recipient_id is None:
            await self.channel_layer.group_send(self.family_group, payload)
        else:
            for uid in {self.user.id, int(recipient_id)}:
                await self.channel_layer.group_send(f"family_{self.family_id}_user_{uid}", payload)

    async def chat_message(self, e):
        await self.send(text_data=json.dumps({"action": "message", "message": e["message"], "tempId": e.get("tempId")}))

    async def chat_typing(self, e):
        if e.get("user") != str(self.user.id):
            await self.send(text_data=json.dumps({"action": "typing", "user": e["user"], "username": e["username"], "recipient": e.get("recipient")}))

    async def chat_read(self, e):
        await self.send(text_data=json.dumps({"action": "read", "reader_id": e["reader_id"], "message_ids": e["message_ids"]}))

    async def chat_status(self, e):
        await self.send(text_data=json.dumps({"action": "status", "user": e["user"], "status": e["status"]}))

    # ==========================================
    # ГЕОЛОКАЦИЯ
    # ==========================================
    async def _on_location(self, data):
        try:
            lat = float(data["lat"])
            lng = float(data["lng"])
        except (KeyError, TypeError, ValueError):
            return
        if not (-90 <= lat <= 90 and -180 <= lng <= 180):
            return
        is_sharing = bool(data.get("is_sharing", True))

        await self._save_location(lat, lng, is_sharing)
        await self.channel_layer.group_send(self.family_group, {
            "type": "location.update",
            "user": str(self.user.id),
            "lat": lat, "lng": lng, "is_sharing": is_sharing,
        })

    async def location_update(self, e):
        if e.get("user") != str(self.user.id):
            await self.send(text_data=json.dumps({"action": "location", "user": e["user"], "lat": e["lat"], "lng": e["lng"], "is_sharing": e["is_sharing"]}))

    # ==========================================
    # ЗВОНКИ (WebRTC)
    # ==========================================
    async def _on_call_offer(self, data):
        callee_id = data.get("callee")
        call_type = data.get("type", "audio")
        if call_type not in ("audio", "video"):
            return
        if not callee_id or not await self._same_family(callee_id):
            return

        call_id = await self._create_call(int(callee_id), call_type)
        await self.channel_layer.group_send(
            f"family_{self.family_id}_user_{int(callee_id)}",
            {"type": "call.offer", "call_id": str(call_id), "caller": str(self.user.id),
             "caller_name": self._display_name(),
             "call_type": call_type, "sdp": data.get("sdp")}
        )

    async def _on_call_answer(self, data):
        caller_id = data.get("caller")
        if not caller_id or not await self._same_family(caller_id):
            return
        updated = await self._update_call(data.get("call_id"), "accepted", user_id=self.user.id)
        if not updated:
            return
        await self.channel_layer.group_send(
            f"family_{self.family_id}_user_{int(caller_id)}",
            {"type": "call.answer", "call_id": str(data.get("call_id")),
             "callee": str(self.user.id), "sdp": data.get("sdp")}
        )

    async def _on_call_ice(self, data):
        target_id = data.get("target")
        if not target_id or not await self._same_family(target_id):
            return
        await self.channel_layer.group_send(
            f"family_{self.family_id}_user_{int(target_id)}",
            {"type": "call.ice", "call_id": str(data.get("call_id")),
             "from": str(self.user.id), "candidate": data.get("candidate")}
        )

    async def _on_call_end(self, data):
        target_id = data.get("target")
        if not target_id or not await self._same_family(target_id):
            return
        status = data.get("status", "ended")
        updated = await self._update_call(data.get("call_id"), status, finalize=True, user_id=self.user.id)
        if not updated:
            return
        await self.channel_layer.group_send(
            f"family_{self.family_id}_user_{int(target_id)}",
            {"type": "call.end", "call_id": str(data.get("call_id")),
             "from": str(self.user.id), "status": status}
        )

    async def call_offer(self, e):
        await self.send(text_data=json.dumps({"action": "call_offer", "call_id": e["call_id"], "caller": e["caller"], "caller_name": e["caller_name"], "call_type": e["call_type"], "sdp": e["sdp"]}))

    async def call_answer(self, e):
        await self.send(text_data=json.dumps({"action": "call_answer", "call_id": e["call_id"], "callee": e["callee"], "sdp": e["sdp"]}))

    async def call_ice(self, e):
        await self.send(text_data=json.dumps({"action": "call_ice", "call_id": e["call_id"], "from": e["from"], "candidate": e["candidate"]}))

    async def call_end(self, e):
        await self.send(text_data=json.dumps({"action": "call_end", "call_id": e["call_id"], "from": e["from"], "status": e["status"]}))

    # ==========================================
    # БД (sync → async)
    # ==========================================
    @database_sync_to_async
    def _auth(self, token):
        if not token:
            return None
        try:
            validated = AccessToken(token)
            return User.objects.get(id=validated["user_id"])
        except (TokenError, KeyError, User.DoesNotExist) as exc:
            logger.info("WS auth failed: %s", exc)
            return None

    @database_sync_to_async
    def _is_member(self):
        return Membership.objects.filter(family_id=self.family_id, user=self.user).exists()

    @database_sync_to_async
    def _same_family(self, uid):
        try:
            uid = int(uid)
        except (TypeError, ValueError):
            return False
        return Membership.objects.filter(family_id=self.family_id, user_id=uid).exists()

    @database_sync_to_async
    def _set_status(self, status):
        User.objects.filter(id=self.user.id).update(status=status, last_seen=timezone.now())

    async def _broadcast_presence(self, status):
        await self.channel_layer.group_send(self.family_group, {
            "type": "chat.status", "user": str(self.user.id), "status": status
        })

    @database_sync_to_async
    def _save_message(self, text, recipient_id):
        msg = ChatMessage.objects.create(family_id=self.family_id, sender=self.user, recipient_id=recipient_id, text=text)
        return {
            "id": str(msg.id),
            "sender": str(self.user.id),
            "sender_name": self._display_name(),
            "recipient": str(recipient_id) if recipient_id else None,
            "text": msg.text,
            "created_at": msg.created_at.isoformat(),
            "is_read": False,
        }

    @database_sync_to_async
    def _mark_read(self, sender_id):
        qs = ChatMessage.objects.filter(family_id=self.family_id, sender_id=sender_id, recipient=self.user, read_at__isnull=True)
        ids = [str(id) for id in qs.values_list("id", flat=True)]
        qs.update(read_at=timezone.now())
        return ids

    @database_sync_to_async
    def _save_location(self, lat, lng, is_sharing):
        Location.objects.update_or_create(user=self.user, family_id=self.family_id, defaults={"lat": lat, "lng": lng, "is_sharing": is_sharing})

    @database_sync_to_async
    def _create_call(self, callee_id, call_type):
        call = Call.objects.create(family_id=self.family_id, caller=self.user, callee_id=callee_id, type=call_type, status="missed")
        return str(call.id)

    @database_sync_to_async
    def _update_call(self, call_id, status, finalize=False, user_id=None):
        call = Call.objects.filter(id=call_id).first()
        if not call:
            return False
        if user_id and call.callee_id != user_id:
            return False
        call.status = status
        if finalize:
            call.ended_at = timezone.now()
            call.duration = int((call.ended_at - call.started_at).total_seconds())
        call.save()
        return True