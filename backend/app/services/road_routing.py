"""OSRM road-connectivity lookups for hilly-terrain delivery corridors."""

from __future__ import annotations

import math
from dataclasses import dataclass

import httpx

from app.core.config import get_settings


class RoutingUnavailableError(Exception):
    """Raised when external road-routing servers cannot be reached."""


@dataclass(frozen=True)
class RoadRouteResult:
    """Outcome of querying a drivable road between origin and destination."""

    road_available: bool
    reason: str | None = None
    distance_meters: int = 0
    duration_minutes: int | None = None
    coordinates: list[list[float]] | None = None
    origin_snap_meters: float = 0.0
    dest_snap_meters: float = 0.0


def _route_endpoints() -> list[str]:
    settings = get_settings()
    urls: list[str] = []
    for raw in (settings.osrm_base_url, settings.osrm_fallback_url):
        cleaned = raw.strip().rstrip("/")
        if cleaned and cleaned not in urls:
            urls.append(cleaned)
    return urls


def fetch_driving_road(
    origin_lat: float,
    origin_lng: float,
    dest_lat: float,
    dest_lng: float,
    *,
    max_dest_snap_meters: float | None = None,
    timeout_seconds: float = 7.0,
) -> RoadRouteResult:
    """Resolve a real drivable road between origin and destination via OSRM.

    Returns ``road_available=False`` when no drivable road connects the points
    or when the destination pin is too far from any mapped road. Raises
    ``RoutingUnavailableError`` only when routing servers are unreachable.
    """
    settings = get_settings()
    snap_limit = (
        max_dest_snap_meters
        if max_dest_snap_meters is not None
        else float(settings.road_snap_max_distance_meters)
    )

    last_error: Exception | None = None
    payload: dict | None = None
    for base_url in _route_endpoints():
        url = (
            f"{base_url}/route/v1/driving/"
            f"{origin_lng:.6f},{origin_lat:.6f};{dest_lng:.6f},{dest_lat:.6f}"
            "?overview=full&geometries=geojson"
        )
        try:
            with httpx.Client(timeout=timeout_seconds) as client:
                resp = client.get(url, headers={"User-Agent": "RoyalCafeDelivery/1.0"})
            if resp.status_code in (200, 400):
                payload = resp.json()
                break
        except (httpx.HTTPError, ValueError) as exc:
            last_error = exc
            continue

    if payload is None:
        raise RoutingUnavailableError(
            "Road routing service is temporarily unreachable."
        ) from last_error

    code = str(payload.get("code", ""))
    routes = payload.get("routes") or []
    waypoints = payload.get("waypoints") or []
    if code in ("NoRoute", "NoSegment") or not routes:
        return RoadRouteResult(
            road_available=False,
            reason="No drivable road connects the restaurant to this place.",
        )
    if code != "Ok":
        return RoadRouteResult(
            road_available=False,
            reason=f"Could not find a road route ({code or 'unknown'}).",
        )

    origin_snap = float(waypoints[0].get("distance", 0.0)) if len(waypoints) >= 1 else 0.0
    dest_snap = float(waypoints[1].get("distance", 0.0)) if len(waypoints) >= 2 else 0.0

    if origin_snap > 400.0:
        return RoadRouteResult(
            road_available=False,
            reason=(
                "Restaurant pin is not near a mapped road "
                f"(nearest road is {round(origin_snap)} m away)."
            ),
            origin_snap_meters=origin_snap,
            dest_snap_meters=dest_snap,
        )

    if dest_snap > snap_limit:
        return RoadRouteResult(
            road_available=False,
            reason=(
                f"No drivable road within {round(snap_limit)} m of this marked spot "
                f"(nearest road is {round(dest_snap)} m away)."
            ),
            origin_snap_meters=origin_snap,
            dest_snap_meters=dest_snap,
        )

    route = routes[0]
    raw_coords = (route.get("geometry") or {}).get("coordinates") or []
    coords = [[float(pt[0]), float(pt[1])] for pt in raw_coords if len(pt) >= 2]
    if len(coords) < 2:
        return RoadRouteResult(
            road_available=False,
            reason="Road geometry returned by router was empty.",
        )

    distance_meters = max(1, round(float(route.get("distance", 0.0))))
    duration_seconds = float(route.get("duration", 0.0))
    # Add 10 min kitchen handoff cushion to driving time for realistic delivery ETA.
    duration_minutes = max(10, min(180, math.ceil(duration_seconds / 60.0) + 10))

    return RoadRouteResult(
        road_available=True,
        distance_meters=distance_meters,
        duration_minutes=duration_minutes,
        coordinates=coords,
        origin_snap_meters=origin_snap,
        dest_snap_meters=dest_snap,
    )


def verify_customer_road_connection(
    rest_lat: float,
    rest_lng: float,
    cust_lat: float,
    cust_lng: float,
    *,
    zone_road_distance_meters: int | None,
    corridor_radius_meters: int,
) -> tuple[bool, str | None]:
    """Confirm a customer pin has a connected road from the restaurant route.

    Returns ``(True, None)`` if reachable along the corridor or if the external
    router is unreachable (falling back to the pre-verified PostGIS 100 m buffer).
    Returns ``(False, reason)`` when OSRM confirms there is no drivable road or
    the spot lies across an unconnected valley detour.
    """
    try:
        result = fetch_driving_road(
            rest_lat,
            rest_lng,
            cust_lat,
            cust_lng,
            max_dest_snap_meters=float(corridor_radius_meters + 60),
            timeout_seconds=4.5,
        )
    except RoutingUnavailableError:
        return True, None

    if not result.road_available:
        return False, result.reason or "No drivable road connects to this location."

    if zone_road_distance_meters and zone_road_distance_meters > 0:
        max_reasonable = max(
            round(zone_road_distance_meters * 1.65),
            zone_road_distance_meters + 1500,
        )
        if result.distance_meters > max_reasonable:
            return (
                False,
                "This location is across a different road/ridge with no direct road "
                "along the marked delivery route.",
            )

    return True, None


def _haversine_meters(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    r = 6_371_000.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lng2 - lng1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * r * math.asin(min(1.0, math.sqrt(a)))


# Verified settlement centers (GeoNames / Wikipedia) around Pranoo, Doda, and Bhaderwah
# where OpenStreetMap lacks or mislabels rural village nodes (e.g. Bhalra vs Nagni).
_LOCAL_VILLAGE_CENTERS: tuple[tuple[str, float, float], ...] = (
    ("Bhalra", 33.02546, 75.69309),
    ("Kapra", 33.01772, 75.69885),
    ("Darodu", 33.02337, 75.65684),
    ("Dranga", 33.01673, 75.67095),
    ("Monda", 33.01688, 75.67027),
    ("Chiralla", 33.04167, 75.67778),
    ("Gatha", 33.00084, 75.70282),
    ("Chinta", 33.01737, 75.72716),
    ("Malnai", 33.08988, 75.58997),
    ("Talao", 33.09940, 75.60195),
    ("Kukrasu", 33.11846, 75.60555),
    ("Bhaderwah", 32.97941, 75.71723),
    ("Doda", 33.14916, 75.54746),
    ("Jai", 33.02614, 75.77302),
    ("Thanala", 32.92580, 75.77036),
)


def resolve_place_name_at_coords(
    lat: float,
    lng: float,
    *,
    timeout_seconds: float = 3.5,
) -> str | None:
    """Resolve the closest settlement/village/locality name at ``(lat, lng)``.

    Checks verified local settlement coordinates first (within 1.2 km), then
    OpenStreetMap Overpass place features (nodes/ways/relations) sorted by
    Haversine distance, then Nominatim reverse-geocoding.
    """
    nearest_local_name: str | None = None
    nearest_local_dist = float("inf")
    for name, vlat, vlng in _LOCAL_VILLAGE_CENTERS:
        dist = _haversine_meters(lat, lng, vlat, vlng)
        if dist <= 1200.0 and dist < nearest_local_dist:
            nearest_local_dist = dist
            nearest_local_name = name
    if nearest_local_name is not None:
        return nearest_local_name

    overpass_query = (
        "[out:json][timeout:3];"
        'nwr["place"~"^(city|town|village|hamlet|suburb|locality|neighbourhood)$"]["name"]'
        f"(around:1800,{lat:.6f},{lng:.6f});out center;"
    )
    try:
        with httpx.Client(timeout=timeout_seconds) as client:
            resp = client.post(
                "https://overpass-api.de/api/interpreter",
                data={"data": overpass_query},
                headers={"User-Agent": "RoyalCafeDelivery/1.0"},
            )
        if resp.status_code == 200:
            elements = resp.json().get("elements") or []
            place_priority = {
                "city": 0,
                "town": 0,
                "village": 1,
                "hamlet": 2,
                "suburb": 2,
                "neighbourhood": 3,
                "locality": 4,
            }
            ranked: list[tuple[float, str]] = []
            for el in elements:
                tags = el.get("tags") or {}
                name = str(tags.get("name") or "").strip()
                center = el.get("center") or {}
                elat = el.get("lat") if el.get("lat") is not None else center.get("lat")
                elng = el.get("lon") if el.get("lon") is not None else center.get("lon")
                if not name or elat is None or elng is None:
                    continue
                dist = _haversine_meters(lat, lng, float(elat), float(elng))
                place_kind = str(tags.get("place") or "locality")
                # Slight preference (+150 m penalty for vague locality/neighbourhood)
                # so named villages/hamlets right next to the pin win cleanly.
                score = dist + (150.0 if place_priority.get(place_kind, 4) >= 3 else 0.0)
                ranked.append((score, name))
            if ranked:
                ranked.sort(key=lambda item: item[0])
                return ranked[0][1]
    except (httpx.HTTPError, ValueError):
        pass

    try:
        with httpx.Client(timeout=timeout_seconds) as client:
            resp = client.get(
                "https://nominatim.openstreetmap.org/reverse",
                params={
                    "lat": f"{lat:.6f}",
                    "lon": f"{lng:.6f}",
                    "format": "json",
                    "zoom": "16",
                    "addressdetails": "1",
                },
                headers={"User-Agent": "RoyalCafeDelivery/1.0"},
            )
        if resp.status_code == 200:
            data = resp.json()
            addr = data.get("address") or {}
            for key in ("village", "town", "hamlet", "suburb", "city", "county"):
                val = str(addr.get(key) or "").strip()
                if val:
                    return val
    except (httpx.HTTPError, ValueError):
        pass

    return None

