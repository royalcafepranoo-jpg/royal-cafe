"""Counts how many times a guest has ordered, for the owner app's visit badge.

A guest is recognised by their phone number, or, for table orders placed
without a phone, by the anonymous device id their browser sends. Two orders
belong to the same guest when they share either one.
"""

from uuid import UUID

from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from app.models.enums import OrderStatus
from app.models.order import Order

_NOT_A_VISIT = {OrderStatus.REJECTED.value, OrderStatus.CANCELLED.value}


def _load_history(db: Session, restaurant_id: UUID, phones: set[str], devices: set[str]) -> list:
    """All orders linked to these phones/devices, following links both ways
    (a phone used on a device that also placed phone-less orders, and so on)."""
    rows: dict[UUID, object] = {}
    for _ in range(4):  # a few hops is plenty for real guests
        conditions = []
        if phones:
            conditions.append(Order.customer_phone.in_(phones))
        if devices:
            conditions.append(Order.guest_device_id.in_(devices))
        if not conditions:
            break
        found = db.execute(
            select(
                Order.id,
                Order.customer_phone,
                Order.guest_device_id,
                Order.created_at,
                Order.status,
            ).where(Order.restaurant_id == restaurant_id, or_(*conditions))
        ).all()
        for row in found:
            rows[row.id] = row
        new_phones = {r.customer_phone for r in found if r.customer_phone} - phones
        new_devices = {r.guest_device_id for r in found if r.guest_device_id} - devices
        if not new_phones and not new_devices:
            break
        phones |= new_phones
        devices |= new_devices
    return list(rows.values())


def visit_numbers(db: Session, restaurant_id: UUID, orders: list[Order]) -> dict[UUID, int]:
    """For each order, which visit it is for that guest (1 = first time).

    Counts the guest's orders up to and including this one, skipping
    rejected and cancelled ones. Orders with neither a phone nor a device id
    are left out (we can't tell who placed them).
    """
    phones = {o.customer_phone for o in orders if o.customer_phone}
    devices = {o.guest_device_id for o in orders if o.guest_device_id}
    if not phones and not devices:
        return {}
    history = _load_history(db, restaurant_id, set(phones), set(devices))

    # Group phones and device ids that belong to the same guest.
    parent: dict[str, str] = {}

    def find(key: str) -> str:
        parent.setdefault(key, key)
        while parent[key] != key:
            parent[key] = parent[parent[key]]
            key = parent[key]
        return key

    def keys(phone: str | None, device: str | None) -> list[str]:
        candidates = (f"p:{phone}" if phone else None, f"d:{device}" if device else None)
        return [k for k in candidates if k]

    for row in history:
        ks = keys(row.customer_phone, row.guest_device_id)
        for k in ks[1:]:
            parent[find(k)] = find(ks[0])

    result: dict[UUID, int] = {}
    for order in orders:
        ks = keys(order.customer_phone, order.guest_device_id)
        if not ks:
            continue
        guest = find(ks[0])
        count = 0
        for row in history:
            row_keys = keys(row.customer_phone, row.guest_device_id)
            if not row_keys or find(row_keys[0]) != guest or row.created_at > order.created_at:
                continue
            if row.id == order.id or row.status not in _NOT_A_VISIT:
                count += 1
        result[order.id] = max(count, 1)
    return result
