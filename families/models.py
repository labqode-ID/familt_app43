# families/models.py
# Шпаргалка: Модели для семей, участников, инвайтов, событий, задач и чата.
# ВАЖНО: ChatMessage теперь имеет поле read_by для отслеживания прочтения.
# НОВОЕ: Личные сообщения (ЛС) — is_private + recipient.

from django.db import models
from django.conf import settings
from core.models import BaseModel


class Family(BaseModel):
    """Модель семьи."""
    name = models.CharField(max_length=100, verbose_name='Название семьи')

    class Meta:
        verbose_name = 'Семья'
        verbose_name_plural = 'Семьи'
        ordering = ['-created_at']

    def __str__(self):
        return self.name


class Membership(BaseModel):
    """Связь пользователя с семьёй."""
    ROLE_CHOICES = (
        ('admin', 'Администратор'),
        ('owner', 'Владелец'),
        ('parent', 'Родитель'),
        ('child', 'Ребёнок'),
        ('viewer', 'Наблюдатель'),
    )

    STATUS_CHOICES = (
        ('online', 'Онлайн'),
        ('offline', 'Оффлайн'),
        ('dnd', 'Не беспокоить'),
    )

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='memberships',
        verbose_name='Пользователь'
    )
    family = models.ForeignKey(
        'Family',
        on_delete=models.CASCADE,
        related_name='memberships',
        verbose_name='Семья'
    )
    role = models.CharField(max_length=20, choices=ROLE_CHOICES, default='child', verbose_name='Роль')
    nickname = models.CharField(max_length=50, blank=True, verbose_name='Никнейм в семье')
    joined_at = models.DateTimeField(auto_now_add=True, verbose_name='Дата вступления')
    is_active = models.BooleanField(default=True, verbose_name='Активен')
    status = models.CharField(max_length=10, choices=STATUS_CHOICES, default='offline', verbose_name='Статус')
    last_seen = models.DateTimeField(auto_now=True, verbose_name='Был в сети')

    class Meta:
        verbose_name = 'Участник семьи'
        verbose_name_plural = 'Участники семьи'
        unique_together = ('user', 'family')
        ordering = ['-joined_at']

    def __str__(self):
        return f'{self.user.email} в {self.family.name} ({self.get_role_display()})'


class FamilyInvite(BaseModel):
    """Приглашение в семью."""
    family = models.ForeignKey('Family', on_delete=models.CASCADE, related_name='invites', verbose_name='Семья')
    code = models.CharField(max_length=64, unique=True, db_index=True, verbose_name='Код приглашения')
    created_by = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='created_invites', verbose_name='Создатель')
    expires_at = models.DateTimeField(null=True, blank=True, verbose_name='Действительно до')
    max_uses = models.PositiveIntegerField(null=True, blank=True, verbose_name='Максимум использований')
    used_count = models.PositiveIntegerField(default=0, verbose_name='Использовано раз')
    is_active = models.BooleanField(default=True, verbose_name='Активно')

    class Meta:
        verbose_name = 'Приглашение'
        verbose_name_plural = 'Приглашения'
        ordering = ['-created_at']

    def __str__(self):
        return f'Приглашение в {self.family.name} (код: {self.code[:8]}...)'

    def is_valid(self):
        from django.utils import timezone
        if not self.is_active:
            return False
        if self.expires_at and timezone.now() > self.expires_at:
            return False
        if self.max_uses and self.used_count >= self.max_uses:
            return False
        return True


class Event(BaseModel):
    """Событие в календаре семьи."""
    family = models.ForeignKey('Family', on_delete=models.CASCADE, related_name='events', verbose_name='Семья')
    title = models.CharField(max_length=200, verbose_name='Название')
    description = models.TextField(blank=True, verbose_name='Описание')
    event_date = models.DateTimeField(verbose_name='Дата события')
    created_by = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='created_events', verbose_name='Создатель')
    notify_users = models.ManyToManyField(settings.AUTH_USER_MODEL, related_name='event_notifications', blank=True, verbose_name='Уведомить')
    notify_at = models.PositiveIntegerField(null=True, blank=True, verbose_name='Напомнить за (минут)')
    is_recurring = models.BooleanField(default=False, verbose_name='Повторяющееся')
    recurrence_rule = models.CharField(max_length=100, blank=True, verbose_name='Правило повторения')
    attachment = models.FileField(upload_to='events/attachments/', blank=True, null=True, verbose_name='Вложение')

    class Meta:
        verbose_name = 'Событие'
        verbose_name_plural = 'События'
        ordering = ['event_date']

    def __str__(self):
        return f'{self.title} ({self.event_date.strftime("%d.%m.%Y")})'


class Task(BaseModel):
    """Модель семейной задачи."""
    STATUS_CHOICES = (
        ('pending', 'В ожидании'),
        ('in_progress', 'В процессе'),
        ('done', 'Выполнено'),
    )

    family = models.ForeignKey('Family', on_delete=models.CASCADE, related_name='tasks', verbose_name='Семья')
    title = models.CharField(max_length=255, verbose_name='Название задачи')
    description = models.TextField(blank=True, verbose_name='Описание')
    assignee = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.SET_NULL, null=True, blank=True, related_name='assigned_tasks', verbose_name='Исполнитель')
    created_by = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='created_tasks', verbose_name='Создатель')
    status = models.CharField(max_length=20, choices=STATUS_CHOICES, default='pending', verbose_name='Статус')
    due_date = models.DateTimeField(null=True, blank=True, verbose_name='Срок выполнения')

    class Meta:
        verbose_name = 'Задача'
        verbose_name_plural = 'Задачи'
        ordering = ['-created_at']

    def __str__(self):
        return f'{self.title} ({self.get_status_display()})'


class ChatMessage(BaseModel):
    """
    Шпаргалка: Модель сообщения в семейном чате.
    read_by — пользователи, которые прочитали сообщение (для статусов ✓✓).
    НОВОЕ: Личные сообщения (ЛС):
    - is_private=True и recipient=<User> — сообщение видно только sender и recipient.
    - is_private=False — обычное сообщение, видят все участники семьи.
    """
    MESSAGE_TYPE_CHOICES = (
        ('text', 'Текст'),
        ('system', 'Системное'),
    )

    family = models.ForeignKey(
        'Family',
        on_delete=models.CASCADE,
        related_name='chat_messages',
        verbose_name='Семья'
    )
    sender = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='sent_messages',
        verbose_name='Отправитель'
    )
    content = models.TextField(verbose_name='Текст сообщения')
    message_type = models.CharField(
        max_length=10,
        choices=MESSAGE_TYPE_CHOICES,
        default='text',
        verbose_name='Тип сообщения'
    )
    # Шпаргалка: Кто прочитал сообщение (для ✓✓ синего)
    read_by = models.ManyToManyField(
        settings.AUTH_USER_MODEL,
        related_name='read_messages',
        blank=True,
        verbose_name='Прочитано'
    )
    # НОВОЕ: Личные сообщения
    is_private = models.BooleanField(
        default=False,
        db_index=True,
        verbose_name='Личное сообщение'
    )
    recipient = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='received_private_messages',
        db_index=True,
        verbose_name='Получатель (для ЛС)'
    )

    class Meta:
        verbose_name = 'Сообщение чата'
        verbose_name_plural = 'Сообщения чата'
        ordering = ['created_at']

    def __str__(self):
        prefix = '🔒 ' if self.is_private else ''
        return f'{prefix}{self.sender.email}: {self.content[:30]}...'