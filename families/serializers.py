# families/serializers.py
# Шпаргалка: Сериализаторы для семей, участников, задач, событий и чата.
# ВАЖНО: MembershipSerializer должен включать status и last_seen для трекинга присутствия.

from rest_framework import serializers
from .models import Family, Membership, FamilyInvite, Event, Task, ChatMessage


class FamilySerializer(serializers.ModelSerializer):
    """Шпаргалка: Сериализатор семьи"""
    class Meta:
        model = Family
        fields = ('id', 'name', 'created_at', 'updated_at')
        read_only_fields = ('id', 'created_at', 'updated_at')


class MembershipSerializer(serializers.ModelSerializer):
    """Шпаргалка: Сериализатор для отображения участника семьи"""
    user_email = serializers.EmailField(source='user.email', read_only=True)
    user_display_name = serializers.SerializerMethodField()

    class Meta:
        model = Membership
        # Шпаргалка: Добавили status и last_seen
        fields = ('id', 'user', 'user_email', 'user_display_name', 'nickname', 'role', 'joined_at', 'is_active', 'status', 'last_seen')
        read_only_fields = ('id', 'user', 'joined_at', 'is_active')

    def get_user_display_name(self, obj):
        return getattr(obj.user, 'first_name', '') or obj.user.email.split('@')[0]


class FamilyInviteSerializer(serializers.ModelSerializer):
    """Шпаргалка: Сериализатор приглашения в семью"""
    class Meta:
        model = FamilyInvite
        fields = ('id', 'family', 'code', 'created_by', 'expires_at', 'max_uses', 'used_count', 'is_active', 'created_at')
        read_only_fields = ('id', 'family', 'code', 'created_by', 'used_count', 'created_at')


class EventSerializer(serializers.ModelSerializer):
    """Шпаргалка: Сериализатор события. Добавляем имя создателя для удобства."""
    created_by_name = serializers.SerializerMethodField(read_only=True)

    class Meta:
        model = Event
        fields = (
            'id', 'family', 'title', 'description', 'event_date', 'created_by',
            'created_by_name', 'notify_users', 'notify_at', 'is_recurring',
            'recurrence_rule', 'attachment', 'created_at', 'updated_at'
        )
        read_only_fields = ('id', 'family', 'created_by', 'created_at', 'updated_at')

    def get_created_by_name(self, obj):
        return getattr(obj.created_by, 'first_name', '') or obj.created_by.email.split('@')[0]


class TaskSerializer(serializers.ModelSerializer):
    """Шпаргалка: Сериализатор задачи"""
    created_by_name = serializers.SerializerMethodField(read_only=True)
    assignee_name = serializers.SerializerMethodField(read_only=True)

    class Meta:
        model = Task
        fields = (
            'id', 'family', 'title', 'description', 'assignee', 'assignee_name',
            'created_by', 'created_by_name', 'status', 'due_date', 'created_at', 'updated_at'
        )
        read_only_fields = ('id', 'family', 'created_by', 'created_at', 'updated_at')

    def get_created_by_name(self, obj):
        return getattr(obj.created_by, 'first_name', '') or obj.created_by.email.split('@')[0]

    def get_assignee_name(self, obj):
        if obj.assignee:
            return getattr(obj.assignee, 'first_name', '') or obj.assignee.email.split('@')[0]
        return None


class ChatMessageSerializer(serializers.ModelSerializer):
    """Шпаргалка: Сериализатор сообщения чата"""
    sender_name = serializers.SerializerMethodField(read_only=True)

    class Meta:
        model = ChatMessage
        fields = ('id', 'family', 'sender', 'sender_name', 'content', 'message_type', 'created_at')
        read_only_fields = ('id', 'family', 'sender', 'created_at')

    def get_sender_name(self, obj):
        return getattr(obj.sender, 'first_name', '') or obj.sender.email.split('@')[0]