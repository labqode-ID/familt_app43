# accounts/urls.py
# Маршруты для аутентификации

from django.urls import path
from rest_framework_simplejwt.views import (
    TokenObtainPairView,
    TokenRefreshView,
)

urlpatterns = [
    # Получение JWT-токена (логин)
    # POST /api/auth/token/
    # Body: {"email": "user@example.com", "password": "password123"}
    path('token/', TokenObtainPairView.as_view(), name='token_obtain_pair'),
    
    # Обновление JWT-токена
    # POST /api/auth/refresh/
    # Body: {"refresh": "<refresh_token>"}
    path('token/refresh/', TokenRefreshView.as_view(), name='token_refresh'),
]