# families/views.py
# Шпаргалка: Все REST API view для приложения families.
# Включает: семьи, участники, инвайты, задачи, события, история чата с поиском.
# ИСПРАВЛЕНО: ChatHistoryView — select_related('sender').prefetch_related('read_by')
#             для устранения N+1 при отдаче истории чата.

from rest_framework import generics, status, permissions, serializers
from rest_framework.response import Response
from rest_framework.pagination import PageNumberPagination
from .models import Family, Membership, FamilyInvite, Task, Event, ChatMessage, Call, Location
from .serializers import (
    FamilySerializer, FamilyInviteSerializer, MembershipSerializer,
    TaskSerializer, EventSerializer, ChatMessageSerializer,
    CallSerializer, LocationSerializer
)
from django.shortcuts import get_object_or_404


# ==========================================
# ПАГИНАЦИЯ ДЛЯ ЧАТА
# ==========================================

class ChatMessagePagination(PageNumberPagination):
    """Шпаргалка: Пагинация для истории чата. Отдаём по 50 сообщений за раз."""
    page_size = 50
    page_size_query_param = 'page_size'
    max_page_size = 100


# ==========================================
# РАЗРЕШЕНИЯ
# ==========================================

class IsFamilyOwner(permissions.BasePermission):
    """Шпаргалка: Разрешение, только владелец семьи может выполнять действие"""
    def has_object_permission(self, request, view, obj):
        membership = Membership.objects.filter(
            user=request.user, 
            family=obj.family,
            role='owner', 
            is_active=True
        ).first()
        return bool(membership)


# ==========================================
# СЕМЬИ
# ==========================================

class FamilyListCreateView(generics.ListCreateAPIView):
    """Шпаргалка: GET - список семей, POST - создание новой семьи"""
    serializer_class = FamilySerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        return Family.objects.filter(
            memberships__user=self.request.user, 
            memberships__is_active=True
        ).distinct()

    def perform_create(self, serializer):
        family = serializer.save()
        nickname = getattr(self.request.user, 'first_name', '') or \
                   getattr(self.request.user, 'email', 'Владелец').split('@')[0]
        Membership.objects.create(
            user=self.request.user,
            family=family,
            role='owner',
            nickname=nickname
        )


# ==========================================
# ИНВАЙТЫ
# ==========================================

class FamilyInviteCreateView(generics.CreateAPIView):
    """Шпаргалка: Создание приглашения в семью (только для owner)"""
    serializer_class = FamilyInviteSerializer
    permission_classes = [permissions.IsAuthenticated, IsFamilyOwner]

    def perform_create(self, serializer):
        membership = Membership.objects.filter(
            user=self.request.user, role='owner', is_active=True
        ).first()
        if not membership:
            raise serializers.ValidationError(
                {"detail": "Вы не являетесь владельцем семьи"}
            )
        serializer.save(family=membership.family, created_by=self.request.user)


class FamilyJoinView(generics.GenericAPIView):
    """Шпаргалка: Вход в семью по инвайт-коду"""
    permission_classes = [permissions.IsAuthenticated]

    def post(self, request, code):
        invite = get_object_or_404(FamilyInvite, code=code)
        
        if not invite.is_valid():
            return Response(
                {"error": "Приглашение недействительно"}, 
                status=status.HTTP_400_BAD_REQUEST
            )
        
        if Membership.objects.filter(
            user=request.user, family=invite.family, is_active=True
        ).exists():
            return Response(
                {"error": "Вы уже состоите в этой семье"}, 
                status=status.HTTP_400_BAD_REQUEST
            )

        if Membership.objects.filter(
            user=request.user, is_active=True
        ).exists():
            return Response(
                {"error": "Вы уже состоите в другой семье"}, 
                status=status.HTTP_400_BAD_REQUEST
            )

        nickname = getattr(request.user, 'first_name', '') or 'Участник'
        Membership.objects.create(
            user=request.user,
            family=invite.family,
            role='child',
            nickname=nickname
        )
        
        invite.used_count += 1
        invite.save()

        return Response({
            "message": f"Вы успешно присоединились к семье '{invite.family.name}'",
            "family_id": str(invite.family.id)
        }, status=status.HTTP_200_OK)


# ==========================================
# УЧАСТНИКИ
# ==========================================

class FamilyMemberListView(generics.ListAPIView):
    """Шпаргалка: Просмотр списка всех активных участников текущей семьи"""
    serializer_class = MembershipSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        user_membership = Membership.objects.filter(
            user=self.request.user, is_active=True
        ).first()
        if not user_membership:
            return Membership.objects.none()
        return Membership.objects.filter(
            family=user_membership.family, is_active=True
        )


class FamilyMemberUpdateView(generics.UpdateAPIView):
    """Шпаргалка: Изменение роли участника (доступно ТОЛЬКО владельцу)"""
    serializer_class = MembershipSerializer
    permission_classes = [permissions.IsAuthenticated, IsFamilyOwner]
    
    def get_queryset(self):
        user_membership = Membership.objects.filter(
            user=self.request.user, is_active=True
        ).first()
        if not user_membership:
            return Membership.objects.none()
        return Membership.objects.filter(
            family=user_membership.family, is_active=True
        )

    def perform_update(self, serializer):
        target_membership = self.get_object()
        new_role = serializer.validated_data.get('role')
        
        if target_membership.role == 'owner' and new_role != 'owner':
            owners_count = Membership.objects.filter(
                family=target_membership.family, role='owner', is_active=True
            ).count()
            if owners_count <= 1:
                raise serializers.ValidationError(
                    "Нельзя понизить роль последнего владельца семьи"
                )
        
        serializer.save()


class FamilyMemberDestroyView(generics.DestroyAPIView):
    """Шпаргалка: Исключение участника из семьи или самостоятельный выход"""
    permission_classes = [permissions.IsAuthenticated]
    
    def get_queryset(self):
        user_membership = Membership.objects.filter(
            user=self.request.user, is_active=True
        ).first()
        if not user_membership:
            return Membership.objects.none()
        return Membership.objects.filter(
            family=user_membership.family, is_active=True
        )

    def perform_destroy(self, instance):
        if instance.user != self.request.user:
            is_owner = Membership.objects.filter(
                user=self.request.user, family=instance.family, 
                role='owner', is_active=True
            ).exists()
            
            if not is_owner:
                raise permissions.PermissionDenied(
                    "Только владелец может исключать других участников"
                )
            
            if instance.role == 'owner':
                owners_count = Membership.objects.filter(
                    family=instance.family, role='owner', is_active=True
                ).count()
                if owners_count <= 1:
                    raise serializers.ValidationError(
                        "Нельзя исключить последнего владельца"
                    )
        
        instance.is_active = False
        instance.save()


# ==========================================
# ЗАДАЧИ
# ==========================================

class TaskListCreateView(generics.ListCreateAPIView):
    """Шпаргалка: GET - список задач семьи, POST - создание новой задачи"""
    serializer_class = TaskSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        user_membership = Membership.objects.filter(
            user=self.request.user, is_active=True
        ).first()
        if not user_membership:
            return Task.objects.none()
        return Task.objects.filter(family=user_membership.family)

    def perform_create(self, serializer):
        user_membership = Membership.objects.filter(
            user=self.request.user, is_active=True
        ).first()
        if not user_membership:
            raise serializers.ValidationError(
                "Вы не состоите ни в одной активной семье"
            )
        serializer.save(
            family=user_membership.family, created_by=self.request.user
        )


class TaskDetailView(generics.RetrieveUpdateDestroyAPIView):
    """Шпаргалка: GET, PATCH (смена статуса), DELETE конкретной задачи"""
    serializer_class = TaskSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        user_membership = Membership.objects.filter(
            user=self.request.user, is_active=True
        ).first()
        if not user_membership:
            return Task.objects.none()
        return Task.objects.filter(family=user_membership.family)


# ==========================================
# СОБЫТИЯ
# ==========================================

class EventListCreateView(generics.ListCreateAPIView):
    """Шпаргалка: GET - список событий семьи, POST - создание нового события"""
    serializer_class = EventSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        user_membership = Membership.objects.filter(
            user=self.request.user, is_active=True
        ).first()
        if not user_membership:
            return Event.objects.none()
        return Event.objects.filter(family=user_membership.family)

    def perform_create(self, serializer):
        user_membership = Membership.objects.filter(
            user=self.request.user, is_active=True
        ).first()
        if not user_membership:
            raise serializers.ValidationError(
                "Вы не состоите ни в одной активной семье"
            )
        serializer.save(
            family=user_membership.family, created_by=self.request.user
        )


class EventDetailView(generics.RetrieveUpdateDestroyAPIView):
    """Шпаргалка: GET, PATCH, DELETE конкретного события"""
    serializer_class = EventSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        user_membership = Membership.objects.filter(
            user=self.request.user, is_active=True
        ).first()
        if not user_membership:
            return Event.objects.none()
        return Event.objects.filter(family=user_membership.family)


# ==========================================
# ИСТОРИЯ ЧАТА С ПОИСКОМ
# ==========================================

class ChatHistoryView(generics.ListAPIView):
    """
    Шпаргалка: Получение истории сообщений чата с пагинацией и поиском.
    GET /api/families/chat/history/?page=1&q=текст
    
    Параметр q (опциональный) - поиск по содержимому сообщений (case-insensitive).
    Отдаёт сообщения в обратном хронологическом порядке (новые сверху).
    """
    serializer_class = ChatMessageSerializer
    permission_classes = [permissions.IsAuthenticated]
    pagination_class = ChatMessagePagination

    def get_queryset(self):
        """Возвращает сообщения только для семьи текущего пользователя"""
        user_membership = Membership.objects.filter(
            user=self.request.user, is_active=True
        ).first()
        
        if not user_membership:
            return ChatMessage.objects.none()
        
        # ФИКС: select_related/prefetch_related убирают N+1 запросы
        # при сериализации sender и read_by для каждого сообщения.
        queryset = ChatMessage.objects.filter(
            family=user_membership.family
        ).select_related('sender').prefetch_related('read_by')
        
        # Шпаргалка: Поиск по содержимому сообщений
        search_query = self.request.query_params.get('q', '').strip()
        if search_query:
            queryset = queryset.filter(content__icontains=search_query)
        
        # Обратный порядок — новые сверху
        return queryset.order_by('-created_at')

# ==========================================
# НОВЫЕ VIEW (спецификация): звонки, геолокация, медиа-сообщения
# ==========================================

def _get_user_family(user):
    """Шпаргалка: хелпер — активная семья пользователя или None."""
    membership = Membership.objects.filter(user=user, is_active=True).first()
    return membership.family if membership else None


class ChatMessageSendView(generics.CreateAPIView):
    """
    Шпаргалка: REST-отправка сообщения с файлом (фото/видео/документ).
    POST /api/families/chat/send/  (multipart/form-data)
    Поля: content, message_type (text|image|video|file), recipient (опц. — ЛС), file.
    Дублирующая функциональность WebSocket (там текст без файлов).
    """
    serializer_class = ChatMessageSerializer
    permission_classes = [permissions.IsAuthenticated]

    def perform_create(self, serializer):
        family = _get_user_family(self.request.user)
        if not family:
            raise serializers.ValidationError("Вы не состоите ни в одной активной семье")
        message = serializer.save(family=family, sender=self.request.user)
        # Отправитель сразу "прочитал" своё сообщение (для корректных ✓✓)
        message.read_by.add(self.request.user)

    def get_queryset(self):
        # Только свои сообщения + общие (история отдаётся через ChatHistoryView)
        return ChatMessage.objects.filter(sender=self.request.user)


class CallListCreateView(generics.ListCreateAPIView):
    """
    Шпаргалка: История звонков семьи + регистрация нового звонка.
    GET  /api/families/calls/ — список (кто, когда, длительность, статус)
    POST /api/families/calls/ — создать запись о звонке (callee_id, type)
    """
    serializer_class = CallSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        family = _get_user_family(self.request.user)
        if not family:
            return Call.objects.none()
        return Call.objects.filter(family=family).select_related('caller', 'callee')

    def perform_create(self, serializer):
        family = _get_user_family(self.request.user)
        if not family:
            raise serializers.ValidationError("Вы не состоите ни в одной активной семье")
        serializer.save(family=family, caller=self.request.user, status='ringing')


class LocationListAPIView(generics.ListAPIView):
    """
    Шпаргалка: Актуальные позиции всех членов семьи для вкладки «Карта».
    GET /api/families/locations/
    """
    serializer_class = LocationSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        family = _get_user_family(self.request.user)
        if not family:
            return Location.objects.none()
        # Показываем только тех, кто включил шаринг
        return Location.objects.filter(family=family, is_sharing=True).select_related('user')


class LocationUpdateView(generics.UpdateAPIView):
    """
    Шпаргалка: Обновление своей позиции / настроек шаринга и geofence.
    PATCH /api/families/locations/me/  {lat, lng, is_sharing, home_lat, home_lng, geofence_radius_m}
    (polling-альтернатива WebSocket location_update)
    """
    serializer_class = LocationSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_object(self):
        family = _get_user_family(self.request.user)
        location, _ = Location.objects.get_or_create(
            user=self.request.user,
            defaults={'family': family, 'lat': 0.0, 'lng': 0.0}
        )
        return location
