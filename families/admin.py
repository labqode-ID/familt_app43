# families/admin.py
# Регистрация моделей семей в админке Django

from django.contrib import admin
from .models import Family, Membership, FamilyInvite, Event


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