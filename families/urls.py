# families/urls.py
# Шпаргалка: URL-маршруты для приложения families.
# Добавлен маршрут для истории чата.

from django.urls import path
from .views import (
    FamilyListCreateView, FamilyInviteCreateView, FamilyJoinView,
    FamilyMemberListView, FamilyMemberUpdateView, FamilyMemberDestroyView,
    TaskListCreateView, TaskDetailView,
    EventListCreateView, EventDetailView,
    ChatHistoryView, ChatMessageSendView, CallListCreateView,
    LocationListAPIView, LocationUpdateView
)

urlpatterns = [
    # === СЕМЬИ ===
    path('', FamilyListCreateView.as_view(), name='family_list_create'),
    path('invite/', FamilyInviteCreateView.as_view(), name='family_invite_create'),
    path('join/<str:code>/', FamilyJoinView.as_view(), name='family_join'),
    
    # === УЧАСТНИКИ ===
    path('members/', FamilyMemberListView.as_view(), name='family_members_list'),
    path('members/<uuid:pk>/role/', FamilyMemberUpdateView.as_view(), name='family_member_update'),
    path('members/<uuid:pk>/delete/', FamilyMemberDestroyView.as_view(), name='family_member_delete'),
    
    # === ЗАДАЧИ (TASKS) ===
    path('tasks/', TaskListCreateView.as_view(), name='task_list_create'),
    path('tasks/<uuid:pk>/', TaskDetailView.as_view(), name='task_detail'),
    
    # === СОБЫТИЯ (EVENTS) ===
    path('events/', EventListCreateView.as_view(), name='event_list_create'),
    path('events/<uuid:pk>/', EventDetailView.as_view(), name='event_detail'),
    
    # === ИСТОРИЯ ЧАТА ===
    path('chat/history/', ChatHistoryView.as_view(), name='chat_history'),
    # Отправка сообщения с файлом (фото/видео/файл), multipart
    path('chat/send/', ChatMessageSendView.as_view(), name='chat_send'),

    # === ЗВОНКИ (ИСТОРИЯ) ===
    path('calls/', CallListCreateView.as_view(), name='call_list_create'),

    # === ГЕОЛОКАЦИЯ ===
    path('locations/', LocationListAPIView.as_view(), name='location_list'),
    path('locations/me/', LocationUpdateView.as_view(), name='location_me'),
]