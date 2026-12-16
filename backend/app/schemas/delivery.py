"""Delivery polygon zone and geospatial eligibility schemas."""

from typing import Literal
from uuid import UUID

from pydantic import BaseModel, Field, field_validator


class GeoJSONPolygon(BaseModel):
    """RFC 7946 GeoJSON Polygon with outer ring (and optional holes) in [lng, lat] order."""

    type: Literal["Polygon"] = "Polygon"
    coordinates: list[list[list[float]]] = Field(min_length=1)

    @field_validator("coordinates")
    @classmethod
    def validate_rings(cls, rings: list[list[list[float]]]) -> list[list[list[float]]]:
        outer = rings[0]
        if len(outer) < 4:
            raise ValueError("Polygon outer ring must have at least 4 coordinate pairs.")
        for ring in rings:
            if len(ring) < 4:
                raise ValueError("Each polygon ring must have at least 4 points.")
            for pt in ring:
                if len(pt) < 2:
                    raise ValueError("Each coordinate must contain [longitude, latitude].")
                lng, lat = pt[0], pt[1]
                if not (-180.0 <= lng <= 180.0 and -90.0 <= lat <= 90.0):
                    raise ValueError("Coordinates out of WGS84 longitude/latitude bounds.")
            if ring[0][0] != ring[-1][0] or ring[0][1] != ring[-1][1]:
                raise ValueError("Polygon ring must be closed (first and last point must match).")
        return rings


class DeliveryZoneCreate(BaseModel):
    name: str = Field(min_length=1, max_length=100)
    boundary: GeoJSONPolygon
    delivery_fee_paise: int = Field(default=0, ge=0, le=500000)
    min_order_paise: int = Field(default=0, ge=0, le=5000000)
    estimated_delivery_minutes: int | None = Field(default=40, ge=5, le=240)
    is_active: bool = True


class DeliveryZoneUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=100)
    boundary: GeoJSONPolygon | None = None
    delivery_fee_paise: int | None = Field(default=None, ge=0, le=500000)
    min_order_paise: int | None = Field(default=None, ge=0, le=5000000)
    estimated_delivery_minutes: int | None = Field(default=None, ge=5, le=240)
    is_active: bool | None = None


class DeliveryZoneResponse(BaseModel):
    id: UUID
    name: str
    zone_type: Literal["POLYGON", "ROAD_CORRIDOR"] = "POLYGON"
    boundary: GeoJSONPolygon
    target_latitude: float | None = None
    target_longitude: float | None = None
    corridor_radius_meters: int | None = None
    road_distance_meters: int | None = None
    route_coordinates: list[list[float]] | None = None
    road_available: bool = True
    delivery_fee_paise: int
    min_order_paise: int
    estimated_delivery_minutes: int | None = None
    is_active: bool


class RoadCorridorPreviewRequest(BaseModel):
    target_latitude: float = Field(ge=-90.0, le=90.0)
    target_longitude: float = Field(ge=-180.0, le=180.0)
    corridor_radius_meters: int = Field(default=100, ge=50, le=2000)
    origin_latitude: float | None = Field(default=None, ge=-90.0, le=90.0)
    origin_longitude: float | None = Field(default=None, ge=-180.0, le=180.0)


class RoadCorridorPreviewResponse(BaseModel):
    road_available: bool
    reason: str | None = None
    origin_latitude: float
    origin_longitude: float
    target_latitude: float
    target_longitude: float
    corridor_radius_meters: int = 100
    road_distance_meters: int = 0
    estimated_travel_minutes: int | None = None
    route_coordinates: list[list[float]] | None = None
    boundary: GeoJSONPolygon | None = None


class RoadCorridorZoneCreate(BaseModel):
    name: str = Field(min_length=1, max_length=100)
    target_latitude: float = Field(ge=-90.0, le=90.0)
    target_longitude: float = Field(ge=-180.0, le=180.0)
    corridor_radius_meters: int = Field(default=100, ge=50, le=2000)
    delivery_fee_paise: int = Field(default=0, ge=0, le=500000)
    min_order_paise: int = Field(default=0, ge=0, le=5000000)
    estimated_delivery_minutes: int | None = Field(default=None, ge=5, le=240)
    is_active: bool = True


class DeliveryCheckRequest(BaseModel):
    latitude: float = Field(ge=-90.0, le=90.0)
    longitude: float = Field(ge=-180.0, le=180.0)


class DeliveryCheckResponse(BaseModel):
    eligible: bool
    zone_id: UUID | None = None
    zone_name: str | None = None
    delivery_place: str | None = None
    delivery_fee_paise: int = 0
    min_order_paise: int = 0
    estimated_delivery_minutes: int | None = None
    road_verified: bool | None = None
    road_distance_meters: int | None = None
    reason: str | None = None
