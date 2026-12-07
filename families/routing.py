# families/routing.py
from django.urls import re_path
from .consumers import FamilyChatConsumer

websocket_urlpatterns = [
    re_path(r"ws/family/(?P<family_id>[0-9a-fA-F-]+)/$", FamilyChatConsumer.as_asgi()),
]