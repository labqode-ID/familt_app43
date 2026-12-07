# accounts/urls.py
from django.urls import path
from rest_framework_simplejwt.views import TokenRefreshView
from .views import UserRegistrationView, CustomTokenObtainPairView, MeView

urlpatterns = [
    # Регистрация нового пользователя
    path('register/', UserRegistrationView.as_view(), name='auth_register'),
    
    # Получение JWT токенов (логин)
    path('token/', CustomTokenObtainPairView.as_view(), name='token_obtain_pair'),
    
    # Обновление JWT токена (refresh)
    path('token/refresh/', TokenRefreshView.as_view(), name='token_refresh'),
    
    # Профиль текущего пользователя (GET/PATCH)
    path('me/', MeView.as_view(), name='auth_me'),
]