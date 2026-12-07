# families/models.py
# Модели семейного приложения: семья, членство, чат, звонки, геолокация и события.

from django.conf import settings
from django.db import models
from core.models import BaseModel

User = settings.AUTH_USER_MODEL


class Family(BaseModel):
    name = models.CharField(max_length=120, verbose_name='Название')
    invite_code = models.CharField(max_length=12, unique=True, verbose_name='Код приглашения')

    class Meta:
        verbose_name = 'Семья'
        verbose_name_plural = 'Семьи'
        ordering = ['-created_at']

    def __str__(self):
        return self.name


class Membership(BaseModel):
    ROLE_ADMIN = "admin"
    ROLE_MEMBER = "member"
    ROLE_CHOICES = [(ROLE_ADMIN, "Админ"), (ROLE_MEMBER, "Участник")]

    family = models.ForeignKey(Family, on_delete=models.CASCADE, related_name="memberships")
    user = models.ForeignKey(User, on_delete=models.CASCADE, related_name="memberships")
    role = models.CharField(max_length=10, choices=ROLE_CHOICES, default=ROLE_MEMBER)
    joined_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        unique_together = ("family", "user")
        verbose_name = 'Участник'
        verbose_name_plural = 'Участники'

    def __str__(self):
        return f"{self.user.email} @ {self.family.name}"


class ChatMessage(BaseModel):
    family = models.ForeignKey(Family, on_delete=models.CASCADE, related_name="messages")
    sender = models.ForeignKey(User, on_delete=models.CASCADE, related_name="sent_messages")
    recipient = models.ForeignKey(User, on_delete=models.CASCADE, related_name="received_messages", null=True, blank=True)
    text = models.TextField(blank=True, default="")
    file = models.FileField(upload_to="chat/", null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    read_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ["created_at"]
        verbose_name = 'Сообщение'
        verbose_name_plural = 'Сообщения'

    @property
    def is_private(self):
        return self.recipient_id is not None


class Call(BaseModel):
    TYPE_AUDIO = "audio"
    TYPE_VIDEO = "video"
    TYPE_CHOICES = [(TYPE_AUDIO, "Аудио"), (TYPE_VIDEO, "Видео")]

    STATUS_MISSED = "missed"
    STATUS_ACCEPTED = "accepted"
    STATUS_REJECTED = "rejected"
    STATUS_ENDED = "ended"
    STATUS_CHOICES = [
        (STATUS_MISSED, "Пропущен"),
        (STATUS_ACCEPTED, "Принят"),
        (STATUS_REJECTED, "Отклонён"),
        (STATUS_ENDED, "Завершён"),
    ]

    family = models.ForeignKey(Family, on_delete=models.CASCADE, related_name="calls")
    caller = models.ForeignKey(User, on_delete=models.CASCADE, related_name="outgoing_calls")
    callee = models.ForeignKey(User, on_delete=models.CASCADE, related_name="incoming_calls")
    type = models.CharField(max_length=6, choices=TYPE_CHOICES)
    status = models.CharField(max_length=10, choices=STATUS_CHOICES, default=STATUS_MISSED)
    started_at = models.DateTimeField(auto_now_add=True)
    ended_at = models.DateTimeField(null=True, blank=True)
    duration = models.PositiveIntegerField(default=0)

    class Meta:
        ordering = ["-started_at"]
        verbose_name = 'Звонок'
        verbose_name_plural = 'Звонки'


class Location(BaseModel):
    user = models.ForeignKey(User, on_delete=models.CASCADE, related_name="locations")
    family = models.ForeignKey(Family, on_delete=models.CASCADE, related_name="locations")
    lat = models.FloatField()
    lng = models.FloatField()
    is_sharing = models.BooleanField(default=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        unique_together = ("user", "family")
        verbose_name = 'Геопозиция'
        verbose_name_plural = 'Геопозиции'


class Event(BaseModel):
    family = models.ForeignKey(Family, on_delete=models.CASCADE, related_name="events")
    title = models.CharField(max_length=200)
    description = models.TextField(blank=True, default="")
    starts_at = models.DateTimeField()
    location = models.CharField(max_length=255, blank=True, default="")
    created_by = models.ForeignKey(User, on_delete=models.CASCADE, related_name="created_events")
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["starts_at"]
        verbose_name = 'Событие'
        verbose_name_plural = 'События'

    def __str__(self):
        return self.title


class EventParticipant(BaseModel):
    event = models.ForeignKey(Event, on_delete=models.CASCADE, related_name="participants")
    user = models.ForeignKey(User, on_delete=models.CASCADE, related_name="event_participations")
    notify_before = models.PositiveIntegerField(default=15)
    is_notified = models.BooleanField(default=False)

    class Meta:
        unique_together = ("event", "user")
        verbose_name = 'Участник события'
        verbose_name_plural = 'Участники события'


class Notification(BaseModel):
    user = models.ForeignKey(User, on_delete=models.CASCADE, related_name="notifications")
    event = models.ForeignKey(Event, on_delete=models.CASCADE, related_name="notifications")
    scheduled_at = models.DateTimeField()
    sent_at = models.DateTimeField(null=True, blank=True)
    type = models.CharField(max_length=20, default="event")

    class Meta:
        verbose_name = 'Уведомление'
        verbose_name_plural = 'Уведомления'


# === СТАРЫЕ МОДЕЛИ (для совместимости, чтобы views.py не падал) ===
import secrets

def _gen_code():
    return secrets.token_urlsafe(8)

class FamilyInvite(BaseModel):
    family = models.ForeignKey(Family, on_delete=models.CASCADE, related_name="invites")
    code = models.CharField(max_length=32, unique=True, default=_gen_code)
    created_by = models.ForeignKey(User, on_delete=models.CASCADE)
    created_at = models.DateTimeField(auto_now_add=True)
    is_active = models.BooleanField(default=True)

class Task(BaseModel):
    family = models.ForeignKey(Family, on_delete=models.CASCADE, related_name="tasks")
    title = models.CharField(max_length=200)
    description = models.TextField(blank=True)
    is_done = models.BooleanField(default=False)
    created_by = models.ForeignKey(User, on_delete=models.CASCADE, related_name="+")
    created_at = models.DateTimeField(auto_now_add=True)