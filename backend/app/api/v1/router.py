"""Main API v1 router."""

from fastapi import APIRouter

from app.api.v1 import (
    auth,
    health,
    owner_delivery,
    owner_menu,
    owner_orders,
    owner_reports,
    owner_restaurant,
    owner_tables,
    payments,
    public_orders,
    public_restaurant,
    ws,
)

api_router = APIRouter()
api_router.include_router(health.router)
api_router.include_router(auth.router)
api_router.include_router(public_restaurant.router)
api_router.include_router(public_orders.router)
api_router.include_router(payments.router)
api_router.include_router(owner_restaurant.router)
api_router.include_router(owner_menu.router)
api_router.include_router(owner_tables.router)
api_router.include_router(owner_delivery.router)
api_router.include_router(owner_orders.router)
api_router.include_router(owner_reports.router)
api_router.include_router(ws.router)
