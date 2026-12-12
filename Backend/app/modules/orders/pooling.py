from dataclasses import dataclass
from decimal import Decimal, ROUND_HALF_UP

from app.core.geo import haversine_km
from app.models.bin import Bin
from app.models.kitchen import Kitchen


@dataclass(frozen=True)
class CandidateBin:
    # Candidate verified bin joined with its kitchen coordinates
    bin_row: Bin
    kitchen: Kitchen
    dist_km: float


@dataclass(frozen=True)
class PoolingResult:
    # Outcome of greedy whole-bin spatial pooling
    sufficient: bool
    selected: list[CandidateBin]
    pooled_kg: Decimal
    available_kg: Decimal
    shortfall_kg: Decimal
    bins_considered: int
    bins_locked: int
    radius_km: float


def select_bins(
    candidates: list[tuple[Bin, Kitchen]],
    buyer_lat: float,
    buyer_lng: float,
    required_kg: Decimal,
) -> PoolingResult:
    # Compute distances and sort closest first, heavier bin weight as tiebreaker
    ranked: list[CandidateBin] = [
        CandidateBin(
            bin_row=bin_row,
            kitchen=kitchen,
            dist_km=haversine_km(kitchen.lat, kitchen.lng, buyer_lat, buyer_lng),
        )
        for bin_row, kitchen in candidates
    ]
    ranked.sort(key=lambda c: (c.dist_km, -c.bin_row.weight_kg, str(c.bin_row.id)))

    total_available = sum(
        (c.bin_row.weight_kg for c in ranked),
        start=Decimal("0.00"),
    ).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)

    if total_available < required_kg:
        shortfall = (required_kg - total_available).quantize(
            Decimal("0.01"),
            rounding=ROUND_HALF_UP,
        )
        return PoolingResult(
            sufficient=False,
            selected=[],
            pooled_kg=Decimal("0.00"),
            available_kg=total_available,
            shortfall_kg=shortfall,
            bins_considered=len(ranked),
            bins_locked=0,
            radius_km=0.0,
        )

    # Greedily select whole bins until cumulative weight covers required_kg
    selected: list[CandidateBin] = []
    pooled = Decimal("0.00")
    for candidate in ranked:
        selected.append(candidate)
        pooled = (pooled + candidate.bin_row.weight_kg).quantize(
            Decimal("0.01"),
            rounding=ROUND_HALF_UP,
        )
        if pooled >= required_kg:
            break

    radius_km = round(max(c.dist_km for c in selected), 2) if selected else 0.0
    return PoolingResult(
        sufficient=True,
        selected=selected,
        pooled_kg=pooled,
        available_kg=total_available,
        shortfall_kg=Decimal("0.00"),
        bins_considered=len(ranked),
        bins_locked=len(selected),
        radius_km=radius_km,
    )
