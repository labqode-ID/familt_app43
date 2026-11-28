# core/models.py
# Базовые модели и утилиты для всего проекта

from django.db import models
import uuid


class BaseModel(models.Model):
    """
    Абстрактная базовая модель с общими полями.
    Наследуется всеми моделями для единообразия.
    """
    # Уникальный идентификатор (UUID вместо auto-increment для безопасности)
    id = models.UUIDField(
        primary_key=True,
        default=uuid.uuid4,
        editable=False,
        db_index=True
    )
    
    # Дата создания (автоматически при создании объекта)
    created_at = models.DateTimeField(
        auto_now_add=True,
        db_index=True,
        verbose_name='Дата создания'
    )
    
    # Дата последнего обновления (автоматически при каждом сохранении)
    updated_at = models.DateTimeField(
        auto_now=True,
        verbose_name='Дата обновления'
    )
    
    class Meta:
        # Делаем модель абстрактной (не создаётся таблица в БД)
        abstract = True
        # Сортировка по умолчанию: новые записи сверху
        ordering = ['-created_at']