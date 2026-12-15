"""Import all ORM models so Alembic and SQLAlchemy metadata discover every table."""

from app.models.audit import AuditLog, Notification
from app.models.customer import Customer, CustomerAddress
from app.models.delivery import DeliveryAssignment, DeliveryZone
from app.models.menu import Category, ItemAddon, ItemVariant, MenuItem
from app.models.order import Order, OrderItem, OrderStatusHistory
from app.models.payment import Payment
from app.models.restaurant import Restaurant
from app.models.table import QRCode, RestaurantTable
from app.models.user import User

__all__ = [
    "AuditLog",
    "Category",
    "Customer",
    "CustomerAddress",
    "DeliveryAssignment",
    "DeliveryZone",
    "ItemAddon",
    "ItemVariant",
    "MenuItem",
    "Notification",
    "Order",
    "OrderItem",
    "OrderStatusHistory",
    "Payment",
    "QRCode",
    "Restaurant",
    "RestaurantTable",
    "User",
]
