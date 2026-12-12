from dataclasses import dataclass
from typing import Any

import httpx

from app.config import Settings
from app.core.geo import GeoWaypoint, format_osrm_coord, haversine_km
from app.core.resilience import with_timeout


@dataclass(frozen=True)
class OsrmTripResult:
    # Parsed OSRM /trip response ordered from furthest kitchen to buyer factory
    ordered_stops: list[GeoWaypoint]
    distance_km: float
    duration_min: float
    geometry: dict[str, Any]


async def fetch_osrm_trip(
    stops: list[GeoWaypoint],
    dest_lat: float,
    dest_lng: float,
    settings: Settings,
) -> OsrmTripResult | None:
    # Call OSRM /trip once with a hard 2s timeout and zero retries
    if not stops:
        return None

    # Place furthest kitchen first so source=first&destination=last ends at buyer
    furthest = max(
        stops,
        key=lambda s: haversine_km(s.lat, s.lng, dest_lat, dest_lng),
    )
    ordered_input = [furthest] + [s for s in stops if s.stop_id != furthest.stop_id]

    coord_parts = [format_osrm_coord(s.lat, s.lng) for s in ordered_input]
    coord_parts.append(format_osrm_coord(dest_lat, dest_lng))
    coords_str = ";".join(coord_parts)

    base_url = settings.OSRM_BASE_URL.rstrip("/")
    url = f"{base_url}/trip/v1/driving/{coords_str}"
    params = {
        "source": "first",
        "destination": "last",
        "roundtrip": "false",
        "geometries": "geojson",
        "overview": "full",
    }

    try:
        async with httpx.AsyncClient() as client:
            response = await with_timeout(
                client.get(url, params=params),
                settings.OSRM_TIMEOUT_SECONDS,
            )
        if response.status_code != 200:
            return None
        data = response.json()
        if data.get("code") != "Ok":
            return None
        trips = data.get("trips") or []
        waypoints = data.get("waypoints") or []
        if not trips or len(waypoints) != len(ordered_input) + 1:
            return None

        trip = trips[0]
        geometry = trip.get("geometry")
        if not isinstance(geometry, dict) or geometry.get("type") != "LineString":
            return None

        # Map OSRM waypoint_index back to the input kitchen stops (excluding trailing destination)
        indexed_stops: list[tuple[int, GeoWaypoint]] = []
        for idx, stop in enumerate(ordered_input):
            wp_info = waypoints[idx]
            trip_pos = wp_info.get("waypoint_index")
            if not isinstance(trip_pos, int):
                return None
            indexed_stops.append((trip_pos, stop))

        indexed_stops.sort(key=lambda item: item[0])
        ordered_stops = [stop for _, stop in indexed_stops]

        distance_km = round(float(trip["distance"]) / 1000.0, 2)
        duration_min = round(float(trip["duration"]) / 60.0, 1)
        return OsrmTripResult(
            ordered_stops=ordered_stops,
            distance_km=distance_km,
            duration_min=duration_min,
            geometry=geometry,
        )
    except Exception:
        return None
