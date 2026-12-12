from dataclasses import dataclass
import math
from uuid import UUID

EARTH_RADIUS_KM = 6371.0
LOCAL_WINDING_FACTOR = 1.25
URBAN_SPEED_KMH = 25.0


@dataclass(frozen=True)
class GeoWaypoint:
    # Stop coordinate carried through pooling and routing calculations
    stop_id: UUID
    lat: float
    lng: float


def haversine_km(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    # Compute great-circle distance in kilometers between two (lat, lng) points
    phi1 = math.radians(lat1)
    phi2 = math.radians(lat2)
    dphi = math.radians(lat2 - lat1)
    dlambda = math.radians(lng2 - lng1)

    a = (
        math.sin(dphi / 2) ** 2
        + math.cos(phi1) * math.cos(phi2) * (math.sin(dlambda / 2) ** 2)
    )
    c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))
    return EARTH_RADIUS_KM * c


def format_osrm_coord(lat: float, lng: float) -> str:
    # Convert DB (lat, lng) floats to OSRM (lng,lat) coordinate string
    return f"{lng:.6f},{lat:.6f}"


def to_geojson_point(lat: float, lng: float) -> list[float]:
    # Convert DB (lat, lng) to GeoJSON [lng, lat] coordinate pair
    return [round(lng, 6), round(lat, 6)]


def nearest_neighbor_route(
    stops: list[GeoWaypoint],
    dest_lat: float,
    dest_lng: float,
) -> tuple[list[GeoWaypoint], float, float, dict]:
    # Start at the kitchen furthest from the buyer factory, visit nearest unvisited, end at buyer
    if not stops:
        return [], 0.0, 0.0, {"type": "LineString", "coordinates": []}

    remaining = list(stops)
    furthest = max(
        remaining,
        key=lambda s: haversine_km(s.lat, s.lng, dest_lat, dest_lng),
    )
    remaining.remove(furthest)
    ordered = [furthest]

    while remaining:
        current = ordered[-1]
        nxt = min(
            remaining,
            key=lambda s: haversine_km(current.lat, current.lng, s.lat, s.lng),
        )
        remaining.remove(nxt)
        ordered.append(nxt)

    # Sum straight-line segments across all kitchens plus final leg to buyer factory
    raw_km = 0.0
    coords: list[list[float]] = []
    for idx, wp in enumerate(ordered):
        coords.append(to_geojson_point(wp.lat, wp.lng))
        if idx > 0:
            prev = ordered[idx - 1]
            raw_km += haversine_km(prev.lat, prev.lng, wp.lat, wp.lng)

    last_wp = ordered[-1]
    raw_km += haversine_km(last_wp.lat, last_wp.lng, dest_lat, dest_lng)
    coords.append(to_geojson_point(dest_lat, dest_lng))

    distance_km = round(raw_km * LOCAL_WINDING_FACTOR, 2)
    duration_min = round((distance_km / URBAN_SPEED_KMH) * 60.0, 1)
    geometry = {"type": "LineString", "coordinates": coords}
    return ordered, distance_km, duration_min, geometry
