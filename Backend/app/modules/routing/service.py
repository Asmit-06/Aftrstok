from dataclasses import dataclass
from decimal import Decimal, ROUND_HALF_UP
import time
from typing import Any

from app.config import RULES, Settings
from app.core.geo import GeoWaypoint, nearest_neighbor_route
from app.core.telemetry import telemetry
from app.models.enums import RouteSource
from app.modules.routing.osrm_client import fetch_osrm_trip


@dataclass(frozen=True)
class RoutePlan:
    # Computed collection route and illustrative CO2 savings ready for persistence
    source: RouteSource
    ordered_stops: list[GeoWaypoint]
    distance_km: Decimal
    duration_min: Decimal
    geometry: dict[str, Any]
    diversion_co2_kg: Decimal
    transport_co2_kg: Decimal
    co2_saved_kg_estimated: Decimal


async def compute_route(
    stops: list[GeoWaypoint],
    dest_lat: float,
    dest_lng: float,
    pooled_kg: Decimal,
    settings: Settings,
) -> RoutePlan:
    # Try OSRM unless forced fallback is active, falling back immediately on any failure
    started = time.perf_counter()
    osrm_result = None
    if not settings.FORCE_OSRM_FALLBACK:
        osrm_result = await fetch_osrm_trip(stops, dest_lat, dest_lng, settings)

    if osrm_result is not None:
        source = RouteSource.OSRM
        ordered_stops = osrm_result.ordered_stops
        distance_km = Decimal(str(osrm_result.distance_km)).quantize(
            Decimal("0.01"),
            rounding=ROUND_HALF_UP,
        )
        duration_min = Decimal(str(osrm_result.duration_min)).quantize(
            Decimal("0.1"),
            rounding=ROUND_HALF_UP,
        )
        geometry = osrm_result.geometry
        elapsed_ms = round((time.perf_counter() - started) * 1000)
        telemetry.emit(
            "OSRM",
            f"routed {len(ordered_stops)} stops, {float(distance_km)} km, {float(duration_min)} min",
            duration_ms=elapsed_ms,
        )
    else:
        ordered_stops, dist_f, dur_f, geometry = nearest_neighbor_route(
            stops,
            dest_lat,
            dest_lng,
        )
        source = RouteSource.LOCAL_FALLBACK
        distance_km = Decimal(str(dist_f)).quantize(
            Decimal("0.01"),
            rounding=ROUND_HALF_UP,
        )
        duration_min = Decimal(str(dur_f)).quantize(
            Decimal("0.1"),
            rounding=ROUND_HALF_UP,
        )
        elapsed_ms = round((time.perf_counter() - started) * 1000)
        reason = "forced fallback" if settings.FORCE_OSRM_FALLBACK else "OSRM timeout/error"
        telemetry.emit(
            "ROUTE-FALLBACK",
            f"{reason}; used LOCAL_FALLBACK ({float(distance_km)} km)",
            duration_ms=elapsed_ms,
            level="WARN",
        )

    diversion_co2_kg = (pooled_kg * RULES.diversion_factor_kgco2_per_kg).quantize(
        Decimal("0.01"),
        rounding=ROUND_HALF_UP,
    )
    transport_co2_kg = (distance_km * RULES.transport_factor_kgco2_per_km).quantize(
        Decimal("0.01"),
        rounding=ROUND_HALF_UP,
    )
    co2_saved_kg_estimated = (diversion_co2_kg - transport_co2_kg).quantize(
        Decimal("0.01"),
        rounding=ROUND_HALF_UP,
    )

    return RoutePlan(
        source=source,
        ordered_stops=ordered_stops,
        distance_km=distance_km,
        duration_min=duration_min,
        geometry=geometry,
        diversion_co2_kg=diversion_co2_kg,
        transport_co2_kg=transport_co2_kg,
        co2_saved_kg_estimated=co2_saved_kg_estimated,
    )
