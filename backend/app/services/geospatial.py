"""PostGIS polygon conversion, validation, and point-in-polygon delivery lookup."""

from uuid import UUID

from fastapi import status
from geoalchemy2.elements import WKBElement, WKTElement
from geoalchemy2.shape import to_shape
from shapely import wkt as shapely_wkt
from shapely.geometry import Point, Polygon, mapping, shape
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.exceptions import AppError
from app.models.delivery import DeliveryZone
from app.schemas.delivery import GeoJSONPolygon


def geojson_to_wkt_polygon(geojson: GeoJSONPolygon) -> WKTElement:
    """Validate GeoJSON polygon geometry with Shapely and return a WGS84 WKTElement."""
    try:
        geom = shape(geojson.model_dump())
    except Exception as exc:
        raise AppError(
            code="INVALID_POLYGON",
            message="Provided delivery boundary is not a valid GeoJSON polygon.",
            status_code=status.HTTP_400_BAD_REQUEST,
        ) from exc

    if not isinstance(geom, Polygon) or not geom.is_valid or geom.area <= 0:
        raise AppError(
            code="INVALID_POLYGON",
            message="Delivery boundary must be a non-empty, non-self-intersecting polygon.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    return WKTElement(geom.wkt, srid=4326)


def boundary_to_geojson(boundary: object) -> GeoJSONPolygon:
    """Convert a PostGIS Geometry/WKT polygon value into a GeoJSONPolygon schema."""
    if isinstance(boundary, WKBElement | WKTElement):
        geom = to_shape(boundary)
    elif isinstance(boundary, str):
        geom = shapely_wkt.loads(boundary)
    else:
        raise ValueError("Unsupported boundary representation.")

    raw = mapping(geom)
    coords = [[[float(pt[0]), float(pt[1])] for pt in ring] for ring in raw["coordinates"]]
    return GeoJSONPolygon(type="Polygon", coordinates=coords)


def find_matching_delivery_zone(
    db: Session,
    restaurant_id: UUID,
    latitude: float,
    longitude: float,
) -> DeliveryZone | None:
    """Find the lowest-fee active DeliveryZone containing (latitude, longitude).

    Uses native PostGIS `ST_Covers` on PostgreSQL and Shapely `covers` on SQLite unit tests.
    """
    dialect_name = db.bind.dialect.name if db.bind is not None else "postgresql"

    if dialect_name == "postgresql":
        point_expr = func.ST_SetSRID(func.ST_MakePoint(longitude, latitude), 4326)
        stmt = (
            select(DeliveryZone)
            .where(
                DeliveryZone.restaurant_id == restaurant_id,
                DeliveryZone.deleted_at.is_(None),
                DeliveryZone.is_active.is_(True),
                func.ST_Covers(DeliveryZone.boundary, point_expr),
            )
            .order_by(DeliveryZone.delivery_fee_paise.asc(), DeliveryZone.created_at.asc())
        )
        return db.scalar(stmt)

    # SQLite unit-test fallback: evaluate exact WGS84 polygon containment via Shapely
    zones = db.scalars(
        select(DeliveryZone)
        .where(
            DeliveryZone.restaurant_id == restaurant_id,
            DeliveryZone.deleted_at.is_(None),
            DeliveryZone.is_active.is_(True),
        )
        .order_by(DeliveryZone.delivery_fee_paise.asc(), DeliveryZone.created_at.asc())
    ).all()
    pt = Point(longitude, latitude)
    for zone in zones:
        geojson = boundary_to_geojson(zone.boundary)
        poly = shape(geojson.model_dump())
        if poly.covers(pt):
            return zone
    return None
