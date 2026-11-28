# config/urls.py
# Маршруты проекта

from django.contrib import admin
from django.urls import path, include
from django.conf import settings
from django.conf.urls.static import static

urlpatterns = [
    # Админка Django
    path('admin/', admin.site.urls),
    
    # API для аутентификации (accounts app)
    path('api/auth/', include('accounts.urls')),
    
    # API для семей (families app)
    path('api/families/', include('families.urls')),
]

# В режиме разработки добавляем обслуживание media-файлов
if settings.DEBUG:
    urlpatterns += static(settings.MEDIA_URL, document_root=settings.MEDIA_ROOT)