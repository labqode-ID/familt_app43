# accounts/views.py
from rest_framework import generics, status, permissions
from rest_framework.response import Response
from rest_framework_simplejwt.views import TokenObtainPairView
from .serializers import (
    UserRegistrationSerializer, 
    CustomTokenObtainPairSerializer,
    UserSerializer
)


class UserRegistrationView(generics.CreateAPIView):
    """
    API-эндпоинт для регистрации: POST /api/auth/register/
    """
    serializer_class = UserRegistrationSerializer
    permission_classes = [permissions.AllowAny]

    def post(self, request, *args, **kwargs):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        user = serializer.save()
        
        return Response({
            "user": {
                "id": user.id,
                "email": user.email,
                "first_name": user.first_name
            },
            "message": "Пользователь успешно зарегистрирован"
        }, status=status.HTTP_201_CREATED)


class CustomTokenObtainPairView(TokenObtainPairView):
    """
    Переопределяем стандартный вид получения токена, чтобы использовать наш кастомный сериализатор.
    POST /api/auth/token/ (или /login/, как у тебя настроено в urls.py)
    """
    serializer_class = CustomTokenObtainPairSerializer
    permission_classes = [permissions.AllowAny]


class MeView(generics.RetrieveUpdateAPIView):
    """
    GET /api/auth/me/ - профиль текущего пользователя.
    PATCH /api/auth/me/ - обновление профиля (аватар, fcm_token).
    """
    serializer_class = UserSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_object(self):
        return self.request.user