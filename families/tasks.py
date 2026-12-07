# families/tasks.py
# Шпаргалка: Фоновые задачи Celery для календаря (спецификация, вкладка 3).
# send_event_notifications — периодическая задача (beat раз в минуту):
# находит события, до которых осталось <= notify_before минут, и которым ещё
# не отправляли уведомление (is_notified), затем:
#   1) сохраняет Notification в БД;
#   2) шлёт WebSocket-событие в группу семьи (in-app уведомление);
#   3) (опционально) отправляет FCM push, если настроены токены.

import json
import logging
from celery import shared_task
from django.utils import timezone
from datetime import timedelta

logger = logging.getLogger(__name__)


@shared_task
def send_event_notifications():
    """Рассылка напоминаний о событиях за N минут до начала."""
    from .models import Event, Notification
    from channels.layers import get_channel_layer
    from asgiref.sync import async_to_sync

    now = timezone.now()
    # События, которые начнутся в ближайшие сутки (окно поиска)
    upcoming = Event.objects.filter(
        event_date__gt=now,
        event_date__lte=now + timedelta(days=1),
        notified_sent=False,  # простой флаг «уведомление разослано»
    ).select_related('family', 'created_by')

    sent_total = 0
    for event in upcoming:
        # За сколько минут напоминать (по умолчанию 15)
        notify_before = event.notify_at if event.notify_at is not None else 15
        remind_at = event.event_date - timedelta(minutes=notify_before)
        if now < remind_at:
            continue  # ещё рано

        channel_layer = get_channel_layer()
        family_member_ids = list(event.family.memberships.filter(
            is_active=True).values_list('user_id', flat=True))

        for user_id in family_member_ids:
            Notification.objects.create(
                user_id=user_id,
                event=event,
                scheduled_at=remind_at,
                sent_at=now,
                type='event_reminder',
            )
            # In-app уведомление через WebSocket (персональная группа)
            try:
                async_to_sync(channel_layer.group_send)(
                    f'family_{event.family_id}_user_{user_id}',
                    {
                        'type': 'incoming_call',  # переиспользуем канал доставки JSON
                        'payload': {
                            'action': 'notification',
                            'title': 'Напоминание о событии',
                            'body': f'«{event.title}» через {notify_before} мин.',
                            'event_id': str(event.id),
                        }
                    }
                )
            except Exception as e:
                logger.error(f'WebSocket notify error: {e}')

        event.notified_sent = True
        event.save(update_fields=['notified_sent'])
        sent_total += 1
        logger.info(f'Уведомления отправлены для события {event.id} («{event.title}»)')

    return f'Отправлено напоминаний: {sent_total}'
