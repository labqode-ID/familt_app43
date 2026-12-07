# families/views.py
# REST API: семьи, участники, сообщения (чат/ЛС), звонки, геолокация, задачи, события.

import secrets
from django.db import transaction
from django.db.models import Q
from rest_framework import viewsets, permissions, mixins, status
from rest_framework.decorators import action
from rest_framework.exceptions import PermissionDenied, ValidationError
from rest_framework.response import Response
from asgiref.sync import async_to_sync
from channels.layers import get_channel_layer

from .models import (
    Family, Membership, ChatMessage, Call,
    Location, Event, Task,
)
from .serializers import (
    FamilySerializer, MembershipSerializer, ChatMessageSerializer,
    CallSerializer, LocationSerializer, EventSerializer, TaskSerializer,
)


def _user_family_ids(user):
    """Set of family ids the user belongs to."""
    return set(Membership.objects.filter(user=user).values_list("family_id", flat=True))


def _is_admin(user, family_id):
    return Membership.objects.filter(
        user=user, family_id=family_id, role=Membership.ROLE_ADMIN
    ).exists()


def _family_param(request):
    """Parse ?family=<id> safely. Returns None if absent, raises if not an integer."""
    raw = request.query_params.get("family")
    if raw in (None, ""):
        return None
    try:
        return int(raw)
    except (TypeError, ValueError):
        raise ValidationError({"family": "Must be an integer."})


class FamilyViewSet(viewsets.ModelViewSet):
    """Families. Members can read; only admins can change or delete."""
    serializer_class = FamilySerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        return Family.objects.filter(id__in=_user_family_ids(self.request.user))

    def perform_create(self, serializer):
        with transaction.atomic():
            family = serializer.save(invite_code=secrets.token_hex(4).upper())
            Membership.objects.create(
                family=family, user=self.request.user, role=Membership.ROLE_ADMIN
            )

    def perform_update(self, serializer):
        if not _is_admin(self.request.user, serializer.instance.id):
            raise PermissionDenied("Only family admins can change the family.")
        serializer.save()

    def perform_destroy(self, instance):
        if not _is_admin(self.request.user, instance.id):
            raise PermissionDenied("Only family admins can delete the family.")
        instance.delete()

    @action(detail=False, methods=["post"])
    def join(self, request):
        """POST /api/families/join/ {invite_code} - join a family."""
        raw = request.data.get("invite_code")
        if not isinstance(raw, str) or not raw.strip():
            return Response({"detail": "Invite code is required."}, status=400)
        code = raw.strip().upper()
        family = Family.objects.filter(invite_code=code).first()
        if not family:
            return Response({"detail": "Invalid invite code."}, status=404)
        Membership.objects.get_or_create(family=family, user=request.user)
        return Response(FamilySerializer(family).data)

    @action(detail=True, methods=["get"])
    def members(self, request, pk=None):
        """GET /api/families/<id>/members/ - members of a family you belong to."""
        if int(pk) not in _user_family_ids(request.user):
            return Response({"detail": "Not found."}, status=404)
        qs = Membership.objects.filter(family_id=pk).select_related("user")
        return Response(MembershipSerializer(qs, many=True).data)


class MessageViewSet(viewsets.ModelViewSet):
    """
    Chat messages. ?family=<id> for the group chat,
    ?family=<id>&recipient=<id> for private messages.
    Users can edit or delete only their own messages.
    """
    serializer_class = ChatMessageSerializer
    permission_classes = [permissions.IsAuthenticated]
    http_method_names = ["get", "post", "delete", "head", "options"]

    def get_queryset(self):
        user = self.request.user
        family_id = _family_param(self.request)
        recipient = self.request.query_params.get("recipient")

        qs = ChatMessage.objects.filter(family_id__in=_user_family_ids(user))
        if family_id is not None:
            qs = qs.filter(family_id=family_id)

        if recipient:
            try:
                recipient_id = int(recipient)
            except (TypeError, ValueError):
                raise ValidationError({"recipient": "Must be an integer."})
            qs = qs.filter(
                Q(sender=user, recipient_id=recipient_id) |
                Q(sender_id=recipient_id, recipient=user)
            )
        else:
            qs = qs.filter(recipient__isnull=True)

        return qs.order_by("created_at").select_related("sender")

    def perform_create(self, serializer):
        msg = serializer.save(sender=self.request.user)
        self._broadcast(msg)

    def perform_destroy(self, instance):
        if instance.sender_id != self.request.user.id:
            raise PermissionDenied("You can delete only your own messages.")
        instance.delete()

    def _broadcast(self, msg):
        """Push the message over WebSocket. A broker failure must not fail the saved request."""
        payload = {"type": "chat.message",
                   "message": ChatMessageSerializer(msg).data, "tempId": None}
        try:
            layer = get_channel_layer()
            if msg.recipient_id:
                async_to_sync(layer.group_send)(f"family_{msg.family_id}_user_{msg.recipient_id}", payload)
                async_to_sync(layer.group_send)(f"family_{msg.family_id}_user_{msg.sender_id}", payload)
            else:
                async_to_sync(layer.group_send)(f"family_{msg.family_id}", payload)
        except Exception:
            import logging
            logging.getLogger(__name__).exception("Failed to broadcast chat message %s", msg.pk)


class TaskViewSet(viewsets.ModelViewSet):
    """Family tasks. Members can edit or delete only tasks they created."""
    serializer_class = TaskSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        family_id = _family_param(self.request)
        qs = Task.objects.filter(family_id__in=_user_family_ids(self.request.user))
        if family_id is not None:
            qs = qs.filter(family_id=family_id)
        return qs.order_by("-created_at")

    def perform_create(self, serializer):
        serializer.save(created_by=self.request.user)

    def _check_owner(self, instance):
        if instance.created_by_id != self.request.user.id:
            raise PermissionDenied("You can change only tasks you created.")

    def perform_update(self, serializer):
        self._check_owner(serializer.instance)
        serializer.save()

    def perform_destroy(self, instance):
        self._check_owner(instance)
        instance.delete()


class EventViewSet(viewsets.ModelViewSet):
    """Calendar events with participants. Only the creator can change or delete an event."""
    serializer_class = EventSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        family_id = _family_param(self.request)
        qs = Event.objects.filter(family_id__in=_user_family_ids(self.request.user))
        if family_id is not None:
            qs = qs.filter(family_id=family_id)
        return qs.order_by("starts_at").prefetch_related("participants__user")

    def perform_create(self, serializer):
        serializer.save(created_by=self.request.user)

    def _check_owner(self, instance):
        if instance.created_by_id != self.request.user.id:
            raise PermissionDenied("Only the creator can change this event.")

    def perform_update(self, serializer):
        self._check_owner(serializer.instance)
        serializer.save()

    def perform_destroy(self, instance):
        self._check_owner(instance)
        instance.delete()


class CallViewSet(mixins.ListModelMixin, mixins.RetrieveModelMixin, viewsets.GenericViewSet):
    """Call history. Read-only: calls are created and updated by the WebSocket consumer."""
    serializer_class = CallSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        family_id = _family_param(self.request)
        qs = Call.objects.filter(family_id__in=_user_family_ids(self.request.user))
        if family_id is not None:
            qs = qs.filter(family_id=family_id)
        return qs.select_related("caller", "callee").order_by("-started_at")


class LocationViewSet(viewsets.ModelViewSet):
    """Current locations of family members (REST fallback to the WebSocket)."""
    serializer_class = LocationSerializer
    permission_classes = [permissions.IsAuthenticated]
    http_method_names = ["get", "post", "patch", "head", "options"]

    def get_queryset(self):
        family_id = _family_param(self.request)
        qs = Location.objects.filter(
            family_id__in=_user_family_ids(self.request.user), is_sharing=True
        )
        if family_id is not None:
            qs = qs.filter(family_id=family_id)
        return qs.select_related("user")

    def perform_create(self, serializer):
        # One row per user and family: update it in place instead of duplicating.
        family = serializer.validated_data["family"]
        obj, _ = Location.objects.update_or_create(
            user=self.request.user,
            family=family,
            defaults={
                "lat": serializer.validated_data["lat"],
                "lng": serializer.validated_data["lng"],
                "is_sharing": serializer.validated_data.get("is_sharing", True),
            },
        )
        serializer.instance = obj

    def perform_update(self, serializer):
        if serializer.instance.user_id != self.request.user.id:
            raise PermissionDenied("You can update only your own location.")
        serializer.save()

    def perform_destroy(self, instance):
        if instance.user_id != self.request.user.id:
            raise PermissionDenied("You can delete only your own location.")
        instance.delete()