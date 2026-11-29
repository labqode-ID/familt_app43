# test_chat.py
import asyncio
import json
import websockets
import requests

print("1. Получаем токен...")
res = requests.post("http://localhost:8000/api/auth/token/", json={
    "email": "finalboss@family.com",
    "password": "password123"
})
token = res.json()["access"]
print("✅ Токен получен!")

# Нам нужен family_id. Получим его из списка семей (с учётом пагинации)
print("2. Получаем ID семьи...")
res = requests.get("http://localhost:8000/api/families/", headers={"Authorization": f"Bearer {token}"})
families_data = res.json()
if "results" in families_data:
    family_id = families_data["results"][0]["id"]
else:
    family_id = families_data[0]["id"]
print(f"✅ ID семьи: {family_id}")

# Шпаргалка: Передаём токен в query-строке для аутентификации в WebSocket
ws_url = f"ws://localhost:8000/ws/families/{family_id}/chat/?token={token}"

async def test_chat():
    print(f"\n3. Подключаемся к WebSocket...")
    try:
        async with websockets.connect(ws_url) as websocket:
            print("✅ Соединение установлено!")
            
            # Отправляем сообщение
            msg = {"type": "text", "content": "Привет из тестового скрипта! 🚀"}
            print(f"📤 Отправляем: {msg}")
            await websocket.send(json.dumps(msg))
            
            # Ждем ответ (эхо от сервера)
            print("⏳ Ожидаем ответ от сервера...")
            response = await websocket.recv()
            data = json.loads(response)
            
            print("\n✅ ПОЛУЧЕНО СООБЩЕНИЕ:")
            print(json.dumps(data, indent=2, ensure_ascii=False))
            print("\n🎉 ЭТАП 3В (ЧАТ В РЕАЛЬНОМ ВРЕМЕНИ) ПОЛНОСТЬЮ ЗАВЕРШЕН! 🎉")
            
    except Exception as e:
        print(f"❌ Ошибка: {e}")

asyncio.run(test_chat())