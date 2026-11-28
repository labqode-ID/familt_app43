# accounts/views.py
from rest_framework import generics, status
from rest_framework.response import Response
from rest_framework_simplejwt.views import TokenObtainPairView
from .serializers import UserRegistrationSerializer, CustomTokenObtainPairSerializer

class UserRegistrationView(generics.CreateAPIView):
    """
    API-эндпоинт для регистрации: POST /api/auth/register/
    """
    serializer_class = UserRegistrationSerializer
    # Разрешаем доступ без аутентификации (только для регистрации)
    permission_classes = [] 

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
    POST /api/auth/token/
    """
    serializer_class = CustomTokenObtainPairSerializer
    permission_classes = []