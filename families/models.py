# families/models.py
# Модели для семей, участников, инвайтов, событий и задач

from django.db import models
from django.conf import settings
from core.models import BaseModel


class Family(BaseModel):
    """
    Модель семьи.
    Группа пользователей, объединённых общим пространством.
    """
    
    # Название семьи
    name = models.CharField(
        max_length=100,
        verbose_name='Название семьи'
    )
    
    class Meta:
        verbose_name = 'Семья'
        verbose_name_plural = 'Семьи'
        ordering = ['-created_at']
    
    def __str__(self):
        return self.name


class Membership(BaseModel):
    """
    Связь пользователя с семьёй (участие в семье).
    Определяет роль пользователя в семье.
    """
    
    # Роли в семье
    ROLE_CHOICES = (
        ('admin', 'Администратор'),
        ('owner', 'Владелец'),      # Создатель семьи, полные права
        ('parent', 'Родитель'),     # Родительские права
        ('child', 'Ребёнок'),       # Ограниченные права
        ('viewer', 'Наблюдатель'),  # Только просмотр
    )
    
    # Пользователь
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='memberships',
        verbose_name='Пользователь'
    )
    
    # Семья
    family = models.ForeignKey(
        'Family',
        on_delete=models.CASCADE,
        related_name='memberships',
        verbose_name='Семья'
    )
    
    # Роль в семье
    role = models.CharField(
        max_length=20,
        choices=ROLE_CHOICES,
        default='child',
        verbose_name='Роль'
    )
    
    # Никнейм в семье (как называют пользователя в семье)
    nickname = models.CharField(
        max_length=50,
        blank=True,
        verbose_name='Никнейм в семье'
    )
    
    # Дата вступления в семью
    joined_at = models.DateTimeField(
        auto_now_add=True,
        verbose_name='Дата вступления'
    )
    
    # Активен ли участник (soft-delete)
    is_active = models.BooleanField(
        default=True,
        verbose_name='Активен'
    )
    
    class Meta:
        verbose_name = 'Участник семьи'
        verbose_name_plural = 'Участники семьи'
        # Один пользователь может быть в одной семье (ограничение)
        unique_together = ('user', 'family')
        ordering = ['-joined_at']
    
    def __str__(self):
        return f'{self.user.email} в {self.family.name} ({self.get_role_display()})'


class FamilyInvite(BaseModel):
    """
    Приглашение в семью (одноразовая или многоразовая ссылка).
    """
    
    # Семья, в которую приглашают
    family = models.ForeignKey(
        'Family',
        on_delete=models.CASCADE,
        related_name='invites',
        verbose_name='Семья'
    )
    
    # Уникальный код приглашения (используется в ссылке)
    code = models.CharField(
        max_length=64,
        unique=True,
        db_index=True,
        verbose_name='Код приглашения'
    )
    
    # Кто создал приглашение
    created_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='created_invites',
        verbose_name='Создатель'
    )
    
    # Срок действия (null = бессрочное)
    expires_at = models.DateTimeField(
        null=True,
        blank=True,
        verbose_name='Действительно до'
    )
    
    # Максимальное количество использований (null = безлимитно)
    max_uses = models.PositiveIntegerField(
        null=True,
        blank=True,
        verbose_name='Максимум использований'
    )
    
    # Счётчик использований
    used_count = models.PositiveIntegerField(
        default=0,
        verbose_name='Использовано раз'
    )
    
    # Активно ли приглашение (можно отозвать)
    is_active = models.BooleanField(
        default=True,
        verbose_name='Активно'
    )
    
    class Meta:
        verbose_name = 'Приглашение'
        verbose_name_plural = 'Приглашения'
        ordering = ['-created_at']
    
    def __str__(self):
        return f'Приглашение в {self.family.name} (код: {self.code[:8]}...)'
    
    def is_valid(self):
        """Проверка, действительно ли приглашение"""
        from django.utils import timezone
        
        # Проверка активности
        if not self.is_active:
            return False
        
        # Проверка срока действия
        if self.expires_at and timezone.now() > self.expires_at:
            return False
        
        # Проверка лимита использований
        if self.max_uses and self.used_count >= self.max_uses:
            return False
        
        return True


class Event(BaseModel):
    """
    Событие в календаре семьи (день рождения, экзамен, секция и т.д.).
    """
    
    # Семья, к которой привязано событие
    family = models.ForeignKey(
        'Family',
        on_delete=models.CASCADE,
        related_name='events',
        verbose_name='Семья'
    )
    
    # Название события
    title = models.CharField(
        max_length=200,
        verbose_name='Название'
    )
    
    # Описание (опционально)
    description = models.TextField(
        blank=True,
        verbose_name='Описание'
    )
    
    # Дата и время события
    event_date = models.DateTimeField(
        verbose_name='Дата события'
    )
    
    # Кто создал событие
    created_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='created_events',
        verbose_name='Создатель'
    )
    
    # Кого уведомить (многие-ко-многим с пользователями)
    notify_users = models.ManyToManyField(
        settings.AUTH_USER_MODEL,
        related_name='event_notifications',
        blank=True,
        verbose_name='Уведомить'
    )
    
    # Когда отправить напоминание (за сколько времени до события)
    # Хранится в минутах (например, 1440 = за 1 день)
    notify_at = models.PositiveIntegerField(
        null=True,
        blank=True,
        verbose_name='Напомнить за (минут)'
    )
    
    # Повторяющееся событие?
    is_recurring = models.BooleanField(
        default=False,
        verbose_name='Повторяющееся'
    )
    
    # Правило повторения (например, "каждую неделю", "каждый месяц")
    # Хранится как строка (можно использовать библиотеку python-dateutil для парсинга)
    recurrence_rule = models.CharField(
        max_length=100,
        blank=True,
        verbose_name='Правило повторения'
    )
    
    # Вложение (файл, фото)
    attachment = models.FileField(
        upload_to='events/attachments/',
        blank=True,
        null=True,
        verbose_name='Вложение'
    )
    
    class Meta:
        verbose_name = 'Событие'
        verbose_name_plural = 'События'
        ordering = ['event_date']
    
    def __str__(self):
        return f'{self.title} ({self.event_date.strftime("%d.%m.%Y")})'


class Task(BaseModel):
    """
    Шпаргалка: Модель семейной задачи.
    Задача, которую можно назначить конкретному члену семьи.
    """
    
    # Статусы задачи
    STATUS_CHOICES = (
        ('pending', 'В ожидании'),
        ('in_progress', 'В процессе'),
        ('done', 'Выполнено'),
    )
    
    # Семья, к которой привязана задача
    family = models.ForeignKey(
        'Family',
        on_delete=models.CASCADE,
        related_name='tasks',
        verbose_name='Семья'
    )
    
    # Название задачи
    title = models.CharField(
        max_length=255,
        verbose_name='Название задачи'
    )
    
    # Описание задачи (опционально)
    description = models.TextField(
        blank=True,
        verbose_name='Описание'
    )
    
    # Кто должен выполнить задачу (может быть пустым, если задача общая)
    assignee = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='assigned_tasks',
        verbose_name='Исполнитель'
    )
    
    # Кто создал задачу
    created_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='created_tasks',
        verbose_name='Создатель'
    )
    
    # Статус задачи
    status = models.CharField(
        max_length=20,
        choices=STATUS_CHOICES,
        default='pending',
        verbose_name='Статус'
    )
    
    # Срок выполнения (опционально)
    due_date = models.DateTimeField(
        null=True,
        blank=True,
        verbose_name='Срок выполнения'
    )
    
    class Meta:
        verbose_name = 'Задача'
        verbose_name_plural = 'Задачи'
        ordering = ['-created_at']
    
    def __str__(self):
        return f'{self.title} ({self.get_status_display()})'