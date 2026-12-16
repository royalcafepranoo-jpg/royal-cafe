"""PostGIS polygon conversion, road-corridor buffering, and delivery zone lookup."""

from __future__ import annotations

import json
import math
from uuid import UUID

from fastapi import status
from geoalchemy2.elements import WKBElement, WKTElement
from geoalchemy2.shape import to_shape
from shapely import wkt as shapely_wkt
from shapely.geometry import LineString, MultiPolygon, Point, Polygon, mapping, shape
from sqlalchemy import func, select, text
from sqlalchemy.orm import Session

from app.core.exceptions import AppError
from app.models.delivery import DeliveryZone
from app.schemas.delivery import GeoJSONPolygon
from app.services.road_routing import verify_customer_road_connection


def extract_point_lat_lng(point_value: object) -> tuple[float | None, float | None]:
    """Safely extract (latitude, longitude) from a PostGIS Geography/Geometry or WKT."""
    if point_value is None:
        return None, None
    try:
        if isinstance(point_value, WKBElement | WKTElement):
            geom = to_shape(point_value)
            return float(geom.y), float(geom.x)
        if isinstance(point_value, str) and point_value.upper().startswith("POINT"):
            coords = point_value[point_value.find("(") + 1 : point_value.find(")")].split()
            return float(coords[1]), float(coords[0])
    except Exception:
        return None, None
    return None, None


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


def _polygon_to_geojson(poly: Polygon) -> GeoJSONPolygon:
    raw = mapping(poly)
    coords = [[[float(pt[0]), float(pt[1])] for pt in ring] for ring in raw["coordinates"]]
    return GeoJSONPolygon(type="Polygon", coordinates=coords)


def build_road_corridor_polygon(
    db: Session,
    route_coordinates: list[list[float]],
    radius_meters: int = 200,
) -> GeoJSONPolygon:
    """Buffer a driving road polyline by ``radius_meters`` (default 200 m).

    Uses PostGIS spherical geography buffering on PostgreSQL and a local metric
    projection + Shapely buffer on SQLite unit tests.
    """
    if len(route_coordinates) < 2:
        raise AppError(
            code="INVALID_ROAD_ROUTE",
            message="Road route must contain at least two coordinates.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    line = LineString([(float(pt[0]), float(pt[1])) for pt in route_coordinates])
    dialect_name = db.bind.dialect.name if db.bind is not None else "postgresql"

    if dialect_name == "postgresql":
        row = db.execute(
            text(
                "SELECT ST_AsGeoJSON("
                "  ST_SimplifyPreserveTopology("
                "    ST_Buffer(ST_GeogFromText(:wkt), :radius)::geometry,"
                "    0.00004"
                "  )"
                ")"
            ),
            {"wkt": line.wkt, "radius": float(radius_meters)},
        ).scalar_one()
        geom = shape(json.loads(str(row)))
    else:
        # Local equirectangular projection in meters centered on the road midpoint.
        mid_lat = float(line.centroid.y)
        mid_lng = float(line.centroid.x)
        meters_per_lat = 111_320.0
        meters_per_lng = max(1.0, 111_320.0 * math.cos(math.radians(mid_lat)))

        metric_line = LineString(
            [
                ((lng - mid_lng) * meters_per_lng, (lat - mid_lat) * meters_per_lat)
                for lng, lat in line.coords
            ]
        )
        buffered_metric = metric_line.buffer(float(radius_meters), quad_segs=8)
        if isinstance(buffered_metric, MultiPolygon):
            buffered_metric = max(buffered_metric.geoms, key=lambda g: g.area)

        def _unproject(ring_coords: list[tuple[float, float]]) -> list[tuple[float, float]]:
            return [
                (mid_lng + x / meters_per_lng, mid_lat + y / meters_per_lat)
                for x, y in ring_coords
            ]

        geom = Polygon(
            _unproject(list(buffered_metric.exterior.coords)),
            [_unproject(list(hole.coords)) for hole in buffered_metric.interiors],
        )

    if isinstance(geom, MultiPolygon):
        geom = max(geom.geoms, key=lambda g: g.area)
    if not isinstance(geom, Polygon) or not geom.is_valid:
        geom = geom.buffer(0)
        if isinstance(geom, MultiPolygon):
            geom = max(geom.geoms, key=lambda g: g.area)
    return _polygon_to_geojson(geom)


def find_matching_delivery_zone_with_reason(
    db: Session,
    restaurant_id: UUID,
    latitude: float,
    longitude: float,
    *,
    restaurant_location: object = None,
    verify_road: bool = False,
) -> tuple[DeliveryZone | None, str | None]:
    """Find the lowest-fee active zone covering (latitude, longitude).

    For ``ROAD_CORRIDOR`` zones, checks both the 200 m buffer containment and
    (when ``verify_road=True``) live road connectivity from the restaurant.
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
                DeliveryZone.road_available.is_(True),
                func.ST_Covers(DeliveryZone.boundary, point_expr),
            )
            .order_by(DeliveryZone.delivery_fee_paise.asc(), DeliveryZone.created_at.asc())
        )
        candidates = db.scalars(stmt).all()
    else:
        zones = db.scalars(
            select(DeliveryZone)
            .where(
                DeliveryZone.restaurant_id == restaurant_id,
                DeliveryZone.deleted_at.is_(None),
                DeliveryZone.is_active.is_(True),
                DeliveryZone.road_available.is_(True),
            )
            .order_by(DeliveryZone.delivery_fee_paise.asc(), DeliveryZone.created_at.asc())
        ).all()
        pt = Point(longitude, latitude)
        candidates = []
        for zone in zones:
            geojson = boundary_to_geojson(zone.boundary)
            poly = shape(geojson.model_dump())
            if poly.covers(pt):
                candidates.append(zone)

    if not candidates:
        return (
            None,
            "Selected location is outside our active delivery area "
            "(must be within 200 m of an active delivery road or inside a delivery zone).",
        )

    if not verify_road:
        return candidates[0], None

    rest_lat, rest_lng = extract_point_lat_lng(restaurant_location)
    last_reason: str | None = None
    for zone in candidates:
        if zone.zone_type != "ROAD_CORRIDOR" or rest_lat is None or rest_lng is None:
            return zone, None
        ok, reason = verify_customer_road_connection(
            rest_lat,
            rest_lng,
            latitude,
            longitude,
            zone_road_distance_meters=zone.road_distance_meters,
            corridor_radius_meters=zone.corridor_radius_meters or 200,
        )
        if ok:
            return zone, None
        last_reason = reason

    return (
        None,
        last_reason or "No drivable road connects from our delivery route to this spot.",
    )


def find_matching_delivery_zone(
    db: Session,
    restaurant_id: UUID,
    latitude: float,
    longitude: float,
) -> DeliveryZone | None:
    """Compatibility wrapper returning only the matched DeliveryZone or None."""
    zone, _ = find_matching_delivery_zone_with_reason(
        db,
        restaurant_id,
        latitude,
        longitude,
        verify_road=False,
    )
    return zone
