# families/models.py
# Шпаргалка: Модели для семей, участников, инвайтов, событий, задач и чата.
# ВАЖНО: ChatMessage теперь имеет поле read_by для отслеживания прочтения.
# НОВОЕ (спецификация): recipient (ЛС), file (фото/видео/файлы), модель Call
#                       (история звонков), модель Location (геолокация семьи).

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
    # НОВОЕ (спецификация): место проведения события и флаг разосланных напоминаний
    location = models.CharField(max_length=255, blank=True, verbose_name='Место')
    notified_sent = models.BooleanField(default=False, verbose_name='Уведомление отправлено')
    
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
    """
    MESSAGE_TYPE_CHOICES = (
        ('text', 'Текст'),
        ('system', 'Системное'),
        # НОВОЕ: медиа-типы сообщений (загружаются в media/chat/)
        ('image', 'Фото'),
        ('video', 'Видео'),
        ('file', 'Файл'),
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
    # НОВОЕ: получатель для личных сообщений (ЛС). null = общее сообщение семьи.
    recipient = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='received_messages',
        null=True,
        blank=True,
        verbose_name='Получатель (ЛС)'
    )
    content = models.TextField(blank=True, verbose_name='Текст сообщения')
    # НОВОЕ: прикреплённый файл (фото/видео/документ)
    file = models.FileField(
        upload_to='chat/%Y/%m/',
        blank=True,
        null=True,
        verbose_name='Файл'
    )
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

    class Meta:
        verbose_name = 'Сообщение чата'
        verbose_name_plural = 'Сообщения чата'
        ordering = ['created_at']

    def __str__(self):
        return f'{self.sender.email}: {self.content[:30]}...'

class Call(BaseModel):
    """
    НОВОЕ (спецификация): Модель истории звонков (WebRTC аудио/видео 1-на-1).
    status: missed — пропущен, accepted — принят, rejected — отклонён, ended — завершён.
    duration_seconds вычисляется из started_at/ended_at.
    """
    TYPE_CHOICES = (
        ('audio', 'Аудиозвонок'),
        ('video', 'Видеозвонок'),
    )
    STATUS_CHOICES = (
        ('ringing', 'Звонит'),      # Ожидает ответа
        ('accepted', 'Принят'),     # Отвечено
        ('rejected', 'Отклонён'),   # Отклонён callee
        ('missed', 'Пропущен'),     # Не дождались ответа
        ('ended', 'Завершён'),      # Завершён после разговора
    )

    family = models.ForeignKey(
        'Family',
        on_delete=models.CASCADE,
        related_name='calls',
        verbose_name='Семья'
    )
    caller = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='outgoing_calls',
        verbose_name='Звонящий'
    )
    callee = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='incoming_calls',
        verbose_name='Получатель звонка'
    )
    type = models.CharField(max_length=5, choices=TYPE_CHOICES, default='audio', verbose_name='Тип')
    status = models.CharField(max_length=10, choices=STATUS_CHOICES, default='ringing', verbose_name='Статус')
    started_at = models.DateTimeField(null=True, blank=True, verbose_name='Начало разговора')
    ended_at = models.DateTimeField(null=True, blank=True, verbose_name='Конец разговора')

    class Meta:
        verbose_name = 'Звонок'
        verbose_name_plural = 'История звонков'
        ordering = ['-created_at']

    def __str__(self):
        return f'{self.caller.email} -> {self.callee.email} ({self.get_status_display()})'

    @property
    def duration_seconds(self):
        """Длительность разговора в секундах (0, если звонок не был принят)."""
        if self.started_at and self.ended_at:
            return int((self.ended_at - self.started_at).total_seconds())
        return 0


class Location(BaseModel):
    """
    НОВОЕ (спецификация): Геолокация пользователя для вкладки «Карта».
    У каждого пользователя одна актуальная запись (OneToOne), история не хранится.
    is_sharing — разрешение на показ позиции (переключатель в UI).
    geofence_radius_m — радиус безопасности в метрах (0 = выключен). Если
    последняя точка пользователя вне дома (home_lat/home_lng + radius) —
    сервер рассылает уведомление семье.
    """
    user = models.OneToOneField(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='location',
        verbose_name='Пользователь'
    )
    family = models.ForeignKey(
        'Family',
        on_delete=models.CASCADE,
        related_name='locations',
        verbose_name='Семья'
    )
    lat = models.FloatField(verbose_name='Широта')
    lng = models.FloatField(verbose_name='Долгота')
    is_sharing = models.BooleanField(default=True, verbose_name='Делюсь геолокацией')
    accuracy = models.FloatField(null=True, blank=True, verbose_name='Точность (м)')
    battery = models.FloatField(null=True, blank=True, verbose_name='Батарея (%)')
    # Радиус безопасности (geofence): дом + метры
    home_lat = models.FloatField(null=True, blank=True, verbose_name='Дом: широта')
    home_lng = models.FloatField(null=True, blank=True, verbose_name='Дом: долгота')
    geofence_radius_m = models.FloatField(null=True, blank=True, verbose_name='Радиус безопасности (м)')
    outside_geofence = models.BooleanField(default=False, verbose_name='Вне зоны')
    # Обновляется вручную из WebSocket (нет auto_now, чтобы отличать от created_at)
    location_updated_at = models.DateTimeField(auto_now=True, verbose_name='Обновлено')

    class Meta:
        verbose_name = 'Геолокация'
        verbose_name_plural = 'Геолокация семьи'
        ordering = ['-location_updated_at']

    def __str__(self):
        return f'{self.user.email}: {self.lat}, {self.lng}'


class Notification(BaseModel):
    """
    НОВОЕ (спецификация): Уведомление пользователя о событии.
    Создаётся фоновой задачей Celery (families/tasks.py) в момент remind_at.
    sent_at == null означает «запланировано, ещё не отправлено».
    """
    TYPE_CHOICES = (
        ('event_reminder', 'Напоминание о событии'),
        ('geofence_alert', 'Выход из зоны безопасности'),
        ('incoming_call', 'Входящий звонок'),
        ('new_message', 'Новое сообщение'),
    )

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE,
        related_name='notifications', verbose_name='Получатель')
    event = models.ForeignKey(
        'Event', on_delete=models.CASCADE, null=True, blank=True,
        related_name='notifications', verbose_name='Событие')
    scheduled_at = models.DateTimeField(verbose_name='Запланировано на')
    sent_at = models.DateTimeField(null=True, blank=True, verbose_name='Отправлено')
    type = models.CharField(max_length=20, choices=TYPE_CHOICES, default='event_reminder',
                            verbose_name='Тип')
    is_read = models.BooleanField(default=False, verbose_name='Прочитано')

    class Meta:
        verbose_name = 'Уведомление'
        verbose_name_plural = 'Уведомления'
        ordering = ['-created_at']

    def __str__(self):
        return f'{self.get_type_display()} -> {self.user.email}'
