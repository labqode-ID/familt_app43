# families/admin.py
from django.contrib import admin
from .models import (
    Family, Membership, ChatMessage, 
    Call, Location, Event, EventParticipant, Notification
)

@admin.register(Family)
class FamilyAdmin(admin.ModelAdmin):
    list_display = ('name', 'invite_code', 'created_at')
    search_fields = ('name', 'invite_code')

@admin.register(Membership)
class MembershipAdmin(admin.ModelAdmin):
    list_display = ('user', 'family', 'role', 'joined_at')
    list_filter = ('role',)

@admin.register(ChatMessage)
class ChatMessageAdmin(admin.ModelAdmin):
    list_display = ('sender', 'recipient', 'text', 'created_at', 'read_at')
    list_filter = ('created_at',)

@admin.register(Call)
class CallAdmin(admin.ModelAdmin):
    list_display = ('caller', 'callee', 'type', 'status', 'duration')
    list_filter = ('type', 'status')

@admin.register(Location)
class LocationAdmin(admin.ModelAdmin):
    list_display = ('user', 'family', 'lat', 'lng', 'is_sharing', 'updated_at')

@admin.register(Event)
class EventAdmin(admin.ModelAdmin):
    list_display = ('title', 'family', 'starts_at', 'created_by')

@admin.register(EventParticipant)
class EventParticipantAdmin(admin.ModelAdmin):
    list_display = ('event', 'user', 'notify_before', 'is_notified')

@admin.register(Notification)
class NotificationAdmin(admin.ModelAdmin):
    list_display = ('user', 'event', 'scheduled_at', 'sent_at')