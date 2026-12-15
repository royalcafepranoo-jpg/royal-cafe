"""Owner sales, channel breakdown, payment breakdown, and best-sellers report schemas."""

from uuid import UUID

from pydantic import BaseModel


class DailySalesPoint(BaseModel):
    date: str
    order_count: int
    revenue_paise: int


class MonthlySalesPoint(BaseModel):
    month: str
    order_count: int
    revenue_paise: int


class OrderTypeBreakdownItem(BaseModel):
    order_type: str
    order_count: int
    revenue_paise: int


class PaymentBreakdownSummary(BaseModel):
    online_paid_count: int
    online_paid_paise: int
    online_pending_or_failed_count: int
    refunded_or_pending_count: int
    refunded_paise: int
    cod_collected_count: int
    cod_collected_paise: int
    cod_pending_count: int
    cod_pending_paise: int


class BestSellerItem(BaseModel):
    menu_item_id: UUID
    item_name: str
    quantity_sold: int
    revenue_paise: int


class SalesReportResponse(BaseModel):
    total_orders: int
    total_revenue_paise: int
    daily_sales: list[DailySalesPoint]
    monthly_sales: list[MonthlySalesPoint]
    orders_by_type: list[OrderTypeBreakdownItem]
    payment_breakdown: PaymentBreakdownSummary
    best_selling_items: list[BestSellerItem]
