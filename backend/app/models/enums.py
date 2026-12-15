"""Domain string enums shared across models, schemas, and services."""

from enum import StrEnum


class UserRole(StrEnum):
    OWNER = "OWNER"
    MANAGER = "MANAGER"
    STAFF = "STAFF"
    DELIVERY_PARTNER = "DELIVERY_PARTNER"


class DietaryType(StrEnum):
    VEG = "VEG"
    NON_VEG = "NON_VEG"
    EGG = "EGG"
    NONE = "NONE"


class OrderType(StrEnum):
    DINE_IN = "DINE_IN"
    DELIVERY = "DELIVERY"
    TAKEAWAY = "TAKEAWAY"


class OrderStatus(StrEnum):
    PENDING = "PENDING"
    ACCEPTED = "ACCEPTED"
    PREPARING = "PREPARING"
    READY = "READY"
    OUT_FOR_DELIVERY = "OUT_FOR_DELIVERY"
    DELIVERED = "DELIVERED"
    COLLECTED = "COLLECTED"
    SERVED = "SERVED"
    REJECTED = "REJECTED"
    CANCELLED = "CANCELLED"


class PaymentMethod(StrEnum):
    ONLINE = "ONLINE"
    COD = "COD"


class OrderPaymentStatus(StrEnum):
    PENDING = "PENDING"
    PAID = "PAID"
    FAILED = "FAILED"
    COD_PENDING = "COD_PENDING"
    COD_COLLECTED = "COD_COLLECTED"
    REFUND_PENDING = "REFUND_PENDING"
    REFUNDED = "REFUNDED"


class PaymentTransactionStatus(StrEnum):
    CREATED = "CREATED"
    AUTHORIZED = "AUTHORIZED"
    CAPTURED = "CAPTURED"
    FAILED = "FAILED"
    COD_PENDING = "COD_PENDING"
    COD_COLLECTED = "COD_COLLECTED"
    REFUND_INITIATED = "REFUND_INITIATED"
    REFUNDED = "REFUNDED"


class DeliveryStatus(StrEnum):
    PENDING = "PENDING"
    ASSIGNED = "ASSIGNED"
    OUT_FOR_DELIVERY = "OUT_FOR_DELIVERY"
    DELIVERED = "DELIVERED"
    FAILED = "FAILED"


class NotificationChannel(StrEnum):
    FCM = "FCM"
    WEBSOCKET = "WEBSOCKET"


class NotificationStatus(StrEnum):
    PENDING = "PENDING"
    SENT = "SENT"
    FAILED = "FAILED"
    ACKED = "ACKED"
