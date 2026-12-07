# accounts/models.py
# Кастомная модель пользователя с входом по email, аватаром и онлайн-статусом.

from django.contrib.auth.models import AbstractBaseUser, BaseUserManager, PermissionsMixin
from django.db import models
from core.models import BaseModel


class UserManager(BaseUserManager):
    """Менеджер для кастомной модели User (вход по email)."""

    def create_user(self, email, password=None, **extra_fields):
        if not email:
            raise ValueError('Email обязателен')
        email = self.normalize_email(email)
        user = self.model(email=email, **extra_fields)
        user.set_password(password)
        user.save(using=self._db)
        return user

    def create_superuser(self, email, password=None, **extra_fields):
        extra_fields.setdefault('is_staff', True)
        extra_fields.setdefault('is_superuser', True)
        if extra_fields.get('is_staff') is not True:
            raise ValueError('Суперпользователь должен иметь is_staff=True')
        if extra_fields.get('is_superuser') is not True:
            raise ValueError('Суперпользователь должен иметь is_superuser=True')
        return self.create_user(email, password, **extra_fields)


class User(AbstractBaseUser, PermissionsMixin, BaseModel):
    """Кастомная модель пользователя. Вход по email."""
    STATUS_ONLINE = "online"
    STATUS_OFFLINE = "offline"
    STATUS_DND = "dnd"
    STATUS_CHOICES = [
        (STATUS_ONLINE, "В сети"),
        (STATUS_OFFLINE, "Не в сети"),
        (STATUS_DND, "Не беспокоить"),
    ]

    email = models.EmailField(unique=True, db_index=True, verbose_name='Email')
    first_name = models.CharField(max_length=100, blank=True, verbose_name='Имя')
    last_name = models.CharField(max_length=100, blank=True, verbose_name='Фамилия')
    phone = models.CharField(max_length=20, blank=True, verbose_name='Телефон')
    avatar = models.ImageField(upload_to='avatars/', blank=True, null=True, verbose_name='Аватар')
    
    # Статус для чата и карты
    status = models.CharField(max_length=10, choices=STATUS_CHOICES, default=STATUS_OFFLINE, verbose_name='Статус')
    # Токен для push-уведомлений
    fcm_token = models.CharField(max_length=255, blank=True, default="", verbose_name='FCM Token')
    
    language = models.CharField(max_length=10, default='ru', choices=[('ru', 'Русский'), ('en', 'English')], verbose_name='Язык')
    timezone = models.CharField(max_length=50, default='Europe/Moscow', verbose_name='Часовой пояс')
    last_seen = models.DateTimeField(null=True, blank=True, verbose_name='Последняя активность')
    
    is_active = models.BooleanField(default=True, verbose_name='Активен')
    is_staff = models.BooleanField(default=False, verbose_name='Персонал')

    objects = UserManager()

    USERNAME_FIELD = 'email'
    REQUIRED_FIELDS = []

    class Meta:
        verbose_name = 'Пользователь'
        verbose_name_plural = 'Пользователи'
        ordering = ['-created_at']

    def __str__(self):
        return self.email

    def get_full_name(self):
        return f'{self.first_name} {self.last_name}'.strip() or self.email