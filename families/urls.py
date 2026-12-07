# families/urls.py
from django.urls import path, include
from rest_framework.routers import DefaultRouter
from .views import (
    FamilyViewSet, MessageViewSet, CallViewSet,
    LocationViewSet, EventViewSet, TaskViewSet,
)

router = DefaultRouter()
# Оставляем пустой путь, так как префикс уже задан в config/urls.py
router.register(r"", FamilyViewSet, basename="family") 
router.register(r"messages", MessageViewSet, basename="message")
router.register(r"tasks", TaskViewSet, basename="task")
router.register(r"events", EventViewSet, basename="event")
router.register(r"calls", CallViewSet, basename="call")
router.register(r"locations", LocationViewSet, basename="location")

urlpatterns = [
    path("", include(router.urls)),
]