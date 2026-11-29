# families/serializers.py

from rest_framework import serializers
from .models import Family, Membership, FamilyInvite, Event, Task, ChatMessage
import uuid


class FamilySerializer(serializers.ModelSerializer):
    """Шпаргалка: Сериализатор для отображения и создания семьи"""
    class Meta:
        model = Family
        fields = ('id', 'name', 'created_at')


class FamilyInviteSerializer(serializers.ModelSerializer):
    """Шпаргалка: Сериализатор для создания инвайт-ссылки"""
    invite_link = serializers.SerializerMethodField()

    class Meta:
        model = FamilyInvite
        fields = ('id', 'code', 'max_uses', 'expires_at', 'invite_link', 'is_active')
        read_only_fields = ('code',)

    def get_invite_link(self, obj):
        request = self.context.get('request')
        if request:
            return f"{request.scheme}://{request.get_host()}/api/families/join/{obj.code}/"
        return f"/api/families/join/{obj.code}/"

    def create(self, validated_data):
        validated_data['code'] = uuid.uuid4().hex[:12].upper()
        return super().create(validated_data)


class MembershipSerializer(serializers.ModelSerializer):
    """Шпаргалка: Сериализатор для отображения участника семьи"""
    user_email = serializers.EmailField(source='user.email', read_only=True)
    user_display_name = serializers.SerializerMethodField()

    class Meta:
        model = Membership
        fields = ('id', 'user', 'user_email', 'user_display_name', 'nickname', 'role', 'joined_at', 'is_active')
        read_only_fields = ('id', 'user', 'joined_at', 'is_active')

    def get_user_display_name(self, obj):
        return getattr(obj.user, 'first_name', '') or obj.user.email.split('@')[0]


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
    """Шпаргалка: Сериализатор задачи. Добавляем имена исполнителя и создателя."""
    assignee_name = serializers.SerializerMethodField(read_only=True)
    created_by_name = serializers.SerializerMethodField(read_only=True)

    class Meta:
        model = Task
        fields = (
            'id', 'family', 'title', 'description', 'assignee', 'assignee_name',
            'created_by', 'created_by_name', 'status', 'due_date', 'created_at', 'updated_at'
        )
        read_only_fields = ('id', 'family', 'created_by', 'created_at', 'updated_at')

    def get_assignee_name(self, obj):
        if obj.assignee:
            return getattr(obj.assignee, 'first_name', '') or obj.assignee.email.split('@')[0]
        return "Не назначен"

    def get_created_by_name(self, obj):
        return getattr(obj.created_by, 'first_name', '') or obj.created_by.email.split('@')[0]


class ChatMessageSerializer(serializers.ModelSerializer):
    """Шпаргалка: Сериализатор сообщения чата. Добавляем имя отправителя."""
    sender_name = serializers.SerializerMethodField(read_only=True)

    class Meta:
        model = ChatMessage
        fields = (
            'id', 'family', 'sender', 'sender_name', 'content', 
            'message_type', 'created_at'
        )
        read_only_fields = ('id', 'family', 'sender', 'created_at')

    def get_sender_name(self, obj):
        return getattr(obj.sender, 'first_name', '') or obj.sender.email.split('@')[0]