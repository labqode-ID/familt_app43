# families/admin.py
# Регистрация моделей семей в админке Django

from django.contrib import admin
from .models import Family, Membership, FamilyInvite, Event, Task, ChatMessage, Call, Location, Notification


@admin.register(Family)
class FamilyAdmin(admin.ModelAdmin):
    """Настройка админки для модели Family"""
    list_display = ('name', 'created_at')
    search_fields = ('name',)


@admin.register(Membership)
class MembershipAdmin(admin.ModelAdmin):
    """Настройка админки для модели Membership"""
    list_display = ('user', 'family', 'role', 'is_active', 'joined_at')
    list_filter = ('role', 'is_active')
    search_fields = ('user__email', 'family__name')


@admin.register(FamilyInvite)
class FamilyInviteAdmin(admin.ModelAdmin):
    """Настройка админки для модели FamilyInvite"""
    list_display = ('family', 'code', 'created_by', 'is_active', 'used_count', 'created_at')
    list_filter = ('is_active',)
    search_fields = ('family__name', 'code')


@admin.register(Event)
class EventAdmin(admin.ModelAdmin):
    """Настройка админки для модели Event"""
    list_display = ('title', 'family', 'event_date', 'created_by', 'is_recurring')
    list_filter = ('is_recurring', 'event_date')
    search_fields = ('title', 'family__name')

@admin.register(Task)
class TaskAdmin(admin.ModelAdmin):
    """Админка задач семьи"""
    list_display = ('title', 'family', 'assignee', 'status', 'due_date')
    list_filter = ('status',)


@admin.register(ChatMessage)
class ChatMessageAdmin(admin.ModelAdmin):
    """Админка сообщений чата (общие и ЛС)"""
    list_display = ('sender', 'family', 'recipient', 'message_type', 'created_at')
    list_filter = ('message_type',)


@admin.register(Call)
class CallAdmin(admin.ModelAdmin):
    """Админка истории звонков"""
    list_display = ('caller', 'callee', 'type', 'status', 'started_at', 'ended_at')
    list_filter = ('type', 'status')


@admin.register(Location)
class LocationAdmin(admin.ModelAdmin):
    """Админка геолокации"""
    list_display = ('user', 'family', 'lat', 'lng', 'is_sharing', 'outside_geofence', 'location_updated_at')


@admin.register(Notification)
class NotificationAdmin(admin.ModelAdmin):
    """Админка уведомлений"""
    list_display = ('user', 'type', 'event', 'scheduled_at', 'sent_at', 'is_read')
