import requests
import json
from datetime import datetime, timedelta

BASE_URL = "http://localhost:8000"
EMAIL = "finalboss@family.com"
PASSWORD = "password123"

print("=" * 60)
print("ТЕСТИРОВАНИЕ ЗАДАЧ И СОБЫТИЙ")
print("=" * 60)

# 1. Логин
print("\n1. Логин...")
res = requests.post(f"{BASE_URL}/api/auth/token/", json={"email": EMAIL, "password": PASSWORD})
if res.status_code != 200:
    print(f"❌ Ошибка логина: {res.text}")
    exit()

token = res.json()["access"]
headers = {"Authorization": f"Bearer {token}", "Content-Type": "application/json"}
print("✅ Токен получен!")

# 2. Создание задачи
print("\n2. Создание задачи 'Купить продукты'...")
task_data = {
    "title": "Купить продукты к ужину",
    "description": "Молоко, хлеб, яйца, сыр",
    "status": "pending"
}
res = requests.post(f"{BASE_URL}/api/families/tasks/", headers=headers, json=task_data)
if res.status_code == 201:
    print("✅ Задача создана!")
    created_task = res.json()
    print(json.dumps(created_task, indent=2, ensure_ascii=False))
    task_id = created_task["id"]
else:
    print(f"❌ Ошибка создания задачи: {res.text}")
    exit()

# 3. Получение списка задач
print(f"\n3. Получение списка задач...")
res = requests.get(f"{BASE_URL}/api/families/tasks/", headers=headers)
if res.status_code == 200:
    tasks_data = res.json()
    print(f"✅ Найдено задач: {tasks_data['count']}")
else:
    print(f"❌ Ошибка получения списка: {res.text}")

# 4. Обновление статуса задачи на "done"
print(f"\n4. Обновление статуса задачи {task_id} на 'done'...")
update_data = {"status": "done"}
res = requests.patch(f"{BASE_URL}/api/families/tasks/{task_id}/", headers=headers, json=update_data)
if res.status_code == 200:
    print("✅ Статус успешно обновлен!")
    updated_task = res.json()
    print(f"Новый статус: {updated_task['status']}")
else:
    print(f"❌ Ошибка обновления: {res.text}")

# 5. Создание события
print(f"\n5. Создание события 'День рождения бабушки'...")
event_date = (datetime.now() + timedelta(days=7)).isoformat()
event_data = {
    "title": "День рождения бабушки",
    "description": "Не забыть купить торт и цветы!",
    "event_date": event_date,
    "notify_at": 1440  # Напомнить за 1 день (1440 минут)
}
res = requests.post(f"{BASE_URL}/api/families/events/", headers=headers, json=event_data)
if res.status_code == 201:
    print("✅ Событие создано!")
    created_event = res.json()
    print(json.dumps(created_event, indent=2, ensure_ascii=False))
else:
    print(f"❌ Ошибка создания события: {res.text}")

# 6. Получение списка событий
print(f"\n6. Получение списка событий...")
res = requests.get(f"{BASE_URL}/api/families/events/", headers=headers)
if res.status_code == 200:
    events_data = res.json()
    print(f"✅ Найдено событий: {events_data['count']}")
else:
    print(f"❌ Ошибка получения списка: {res.text}")

print("\n" + "=" * 60)
print("🎉 ЭТАП 3Б (ЗАДАЧИ И СОБЫТИЯ) ПОЛНОСТЬЮ ЗАВЕРШЕН! 🎉")
print("=" * 60)