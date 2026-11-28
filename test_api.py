import requests
import json

BASE_URL = "http://localhost:8000"
EMAIL = "finalboss@family.com"
PASSWORD = "password123"

print("1. Логин...")
res = requests.post(f"{BASE_URL}/api/auth/token/", json={"email": EMAIL, "password": PASSWORD})
if res.status_code != 200:
    print(f"❌ Ошибка логина: {res.text}")
    exit()

token = res.json()["access"]
print("✅ Токен получен!")
headers = {"Authorization": f"Bearer {token}", "Content-Type": "application/json"}

print("\n2. Получение списка участников...")
res = requests.get(f"{BASE_URL}/api/families/members/", headers=headers)
if res.status_code != 200:
    print(f"❌ Ошибка: {res.text}")
    exit()
    
members_data = res.json()
print(json.dumps(members_data, indent=2, ensure_ascii=False))

# ИСПРАВЛЕНИЕ: берем данные из ключа "results", так как включена пагинация
results_list = members_data.get("results", [])
if not results_list:
    print("⚠️ Список участников пуст!")
    exit()

member_id = results_list[0]["id"]
print(f"\n✅ Найден ID участника для теста: {member_id}")

print(f"\n3. Изменение роли участника {member_id} на 'admin'...")
res = requests.patch(f"{BASE_URL}/api/families/members/{member_id}/role/", headers=headers, json={"role": "admin"})

if res.status_code == 200:
    print("✅ Успешно! Обновленные данные:")
    print(json.dumps(res.json(), indent=2, ensure_ascii=False))
    print("\n🎉 ЭТАП 3А (УПРАВЛЕНИЕ УЧАСТНИКАМИ) ПОЛНОСТЬЮ ЗАВЕРШЕН! 🎉")
else:
    print(f"❌ Ошибка при обновлении: {res.text}")