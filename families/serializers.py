from django.db import transaction
from rest_framework import serializers
from accounts.serializers import UserSerializer
from .models import (
    Family, Membership, ChatMessage, Call,
    Location, Event, EventParticipant, Task
)

class FamilyMemberCheckMixin:
    """Makes sure the requesting user belongs to the family they reference."""

    def _request_user(self):
        request = self.context.get("request")
        return getattr(request, "user", None)

    def _require_membership(self, family):
        user = self._request_user()
        if user is None or not user.is_authenticated:
            raise serializers.ValidationError("Authentication required.")
        if family is None:
            raise serializers.ValidationError("Family is required.")
        if not Membership.objects.filter(family=family, user=user).exists():
            raise serializers.ValidationError("You are not a member of this family.")
        return family


class MembershipSerializer(serializers.ModelSerializer):
    user = UserSerializer(read_only=True)

    class Meta:
        model = Membership
        fields = ["id", "user", "role", "joined_at"]
        read_only_fields = fields


class FamilySerializer(serializers.ModelSerializer):
    members = MembershipSerializer(source="memberships", many=True, read_only=True)
    members_count = serializers.IntegerField(source="memberships.count", read_only=True)

    class Meta:
        model = Family
        fields = ["id", "name", "invite_code", "created_at", "members", "members_count"]
        read_only_fields = ["invite_code", "created_at"]


class ChatMessageSerializer(FamilyMemberCheckMixin, serializers.ModelSerializer):
    sender = UserSerializer(read_only=True)
    is_private = serializers.BooleanField(read_only=True)

    class Meta:
        model = ChatMessage
        fields = [
            "id", "family", "sender", "recipient", "text",
            "file", "created_at", "read_at", "is_private",
        ]
        read_only_fields = ["id", "sender", "created_at", "read_at", "is_private"]

    def validate_family(self, family):
        return self._require_membership(family)

    def validate(self, attrs):
        family = attrs.get("family", getattr(self.instance, "family", None))
        recipient = attrs.get("recipient", getattr(self.instance, "recipient", None))
        text = (attrs.get("text") or "").strip()
        file = attrs.get("file")

        if not text and not file:
            raise serializers.ValidationError("A message needs text or a file.")
        attrs["text"] = text

        if recipient is not None:
            if recipient == self._request_user():
                raise serializers.ValidationError({"recipient": "You cannot message yourself."})
            if not Membership.objects.filter(family=family, user=recipient).exists():
                raise serializers.ValidationError({"recipient": "Recipient is not a member of this family."})
        return attrs

    # ДОБАВЛЕНО: перехватываем sender из views.py
    def create(self, validated_data):
        validated_data.pop('sender', None)
        validated_data['sender'] = self._request_user()
        return super().create(validated_data)


class CallSerializer(serializers.ModelSerializer):
    caller = UserSerializer(read_only=True)
    callee = UserSerializer(read_only=True)

    class Meta:
        model = Call
        fields = ["id", "family", "caller", "callee", "type", "status",
                  "started_at", "ended_at", "duration"]
        read_only_fields = fields


class LocationSerializer(FamilyMemberCheckMixin, serializers.ModelSerializer):
    user = UserSerializer(read_only=True)
    lat = serializers.FloatField(min_value=-90, max_value=90)
    lng = serializers.FloatField(min_value=-180, max_value=180)

    class Meta:
        model = Location
        fields = ["id", "user", "family", "lat", "lng", "is_sharing", "updated_at"]
        read_only_fields = ["id", "user", "updated_at"]

    def validate_family(self, family):
        return self._require_membership(family)


class EventParticipantSerializer(serializers.ModelSerializer):
    user = UserSerializer(read_only=True)

    class Meta:
        model = EventParticipant
        fields = ["id", "user", "notify_before", "is_notified"]
        read_only_fields = ["id", "is_notified"]


class EventParticipantInputSerializer(serializers.Serializer):
    user_id = serializers.IntegerField(min_value=1)
    notify_before = serializers.IntegerField(min_value=0, max_value=10080, default=15)


class EventSerializer(FamilyMemberCheckMixin, serializers.ModelSerializer):
    created_by = UserSerializer(read_only=True)
    participants = EventParticipantSerializer(many=True, read_only=True)
    participants_data = EventParticipantInputSerializer(many=True, write_only=True, required=False)

    class Meta:
        model = Event
        fields = ["id", "family", "title", "description", "starts_at", "location",
                  "created_by", "created_at", "participants", "participants_data"]
        read_only_fields = ["id", "created_by", "created_at", "participants"]

    def validate_family(self, family):
        return self._require_membership(family)

    def validate(self, attrs):
        family = attrs.get("family", getattr(self.instance, "family", None))
        items = attrs.get("participants_data")
        if items is None:
            return attrs

        user_ids = [item["user_id"] for item in items]
        if len(user_ids) != len(set(user_ids)):
            raise serializers.ValidationError({"participants_data": "Each user can only be added once."})

        valid_ids = set(
            Membership.objects.filter(family=family, user_id__in=user_ids)
            .values_list("user_id", flat=True)
        )
        if set(user_ids) - valid_ids:
            raise serializers.ValidationError(
                {"participants_data": "Some users are not members of this family."}
            )
        return attrs

    def _save_participants(self, event, items):
        EventParticipant.objects.bulk_create([
            EventParticipant(event=event, user_id=item["user_id"],
                             notify_before=item["notify_before"])
            for item in items
        ])

    @transaction.atomic
    def create(self, validated_data):
        participants = validated_data.pop("participants_data", [])
        # ДОБАВЛЕНО: перехватываем created_by из views.py
        validated_data.pop('created_by', None)
        validated_data.setdefault("created_by", self._request_user())
        event = Event.objects.create(**validated_data)
        self._save_participants(event, participants)
        return event

    @transaction.atomic
    def update(self, instance, validated_data):
        participants = validated_data.pop("participants_data", None)
        for attr, value in validated_data.items():
            setattr(instance, attr, value)
        instance.save()
        if participants is not None:
            EventParticipant.objects.filter(event=instance).delete()
            self._save_participants(instance, participants)
        return instance


class TaskSerializer(FamilyMemberCheckMixin, serializers.ModelSerializer):
    class Meta:
        model = Task
        fields = ["id", "family", "title", "description", "is_done", "created_at"]
        read_only_fields = ["id", "created_at"]

    def validate_family(self, family):
        return self._require_membership(family)

    # ДОБАВЛЕНО: перехватываем created_by из views.py
    def create(self, validated_data):
        validated_data.pop('created_by', None)
        validated_data['created_by'] = self._request_user()
        return super().create(validated_data)