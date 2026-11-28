# accounts/models.py
# Кастомная модель пользователя и менеджер

from django.contrib.auth.models import AbstractBaseUser, BaseUserManager, PermissionsMixin
from django.db import models
from core.models import BaseModel


class UserManager(BaseUserManager):
    """
    Менеджер для кастомной модели User.
    Определяет, как создавать пользователей.
    """
    
    def create_user(self, email, password=None, **extra_fields):
        """
        Создание обычного пользователя.
        
        Args:
            email: Email пользователя (обязательный)
            password: Пароль (опциональный, но рекомендуемый)
            **extra_fields: Дополнительные поля (first_name, last_name и т.д.)
        """
        # Проверка, что email указан
        if not email:
            raise ValueError('Email обязателен')
        
        # Нормализация email (приведение к нижнему регистру)
        email = self.normalize_email(email)
        
        # Создание объекта пользователя
        user = self.model(email=email, **extra_fields)
        
        # Установка пароля (хэширование)
        user.set_password(password)
        
        # Сохранение в БД
        user.save(using=self._db)
        
        return user
    
    def create_superuser(self, email, password=None, **extra_fields):
        """
        Создание суперпользователя (администратора).
        
        Args:
            email: Email суперпользователя
            password: Пароль
            **extra_fields: Дополнительные поля
        """
        # Суперпользователь всегда активен и является персоналом
        extra_fields.setdefault('is_staff', True)
        extra_fields.setdefault('is_superuser', True)
        
        # Проверка флагов
        if extra_fields.get('is_staff') is not True:
            raise ValueError('Суперпользователь должен иметь is_staff=True')
        if extra_fields.get('is_superuser') is not True:
            raise ValueError('Суперпользователь должен иметь is_superuser=True')
        
        return self.create_user(email, password, **extra_fields)


class User(AbstractBaseUser, PermissionsMixin, BaseModel):
    """
    Кастомная модель пользователя.
    Вход по email (не по username).
    """
    
    # Email — основной идентификатор (уникальный, индекс для быстрого поиска)
    email = models.EmailField(
        unique=True,
        db_index=True,
        verbose_name='Email'
    )
    
    # Имя и фамилия
    first_name = models.CharField(
        max_length=100,
        blank=True,
        verbose_name='Имя'
    )
    last_name = models.CharField(
        max_length=100,
        blank=True,
        verbose_name='Фамилия'
    )
    
    # Телефон (опционально, для SMS-инвайтов в будущем)
    phone = models.CharField(
        max_length=20,
        blank=True,
        verbose_name='Телефон'
    )
    
    # Аватар (загружается в media/avatars/)
    avatar = models.ImageField(
        upload_to='avatars/',
        blank=True,
        null=True,
        verbose_name='Аватар'
    )
    
    # Язык интерфейса (для локализации)
    language = models.CharField(
        max_length=10,
        default='ru',
        choices=[
            ('ru', 'Русский'),
            ('en', 'English'),
        ],
        verbose_name='Язык'
    )
    
    # Часовой пояс пользователя
    timezone = models.CharField(
        max_length=50,
        default='UTC',
        verbose_name='Часовой пояс'
    )
    
    # Последняя активность (для онлайн-статуса)
    last_seen = models.DateTimeField(
        null=True,
        blank=True,
        verbose_name='Последняя активность'
    )
    
    # Стандартные поля Django
    is_active = models.BooleanField(
        default=True,
        verbose_name='Активен'
    )
    is_staff = models.BooleanField(
        default=False,
        verbose_name='Персонал'
    )
    
    # Указываем наш кастомный менеджер
    objects = UserManager()
    
    # Поле, используемое для аутентификации (email вместо username)
    USERNAME_FIELD = 'email'
    
    # Поля, обязательные при создании суперпользователя
    REQUIRED_FIELDS = []
    
    class Meta:
        verbose_name = 'Пользователь'
        verbose_name_plural = 'Пользователи'
        ordering = ['-created_at']
    
    def __str__(self):
        """Строковое представление объекта"""
        return self.email
    
    def get_full_name(self):
        """Полное имя пользователя"""
        return f'{self.first_name} {self.last_name}'.strip() or self.email