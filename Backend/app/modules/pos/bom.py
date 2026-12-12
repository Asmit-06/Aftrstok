from decimal import Decimal, ROUND_HALF_UP
from typing import Iterable

from app.config import RULES
from app.models.enums import BinCategory


def calculate_waste(items: Iterable[tuple[str, int]]) -> tuple[dict[BinCategory, Decimal], list[str]]:
    # Accumulate raw Decimal totals per category, then round once to 2 decimal places
    raw_totals: dict[BinCategory, Decimal] = {}
    ignored_items: list[str] = []

    for item_code, quantity in items:
        mapping = RULES.waste_ratios_kg_per_item.get(item_code)
        if mapping is None:
            ignored_items.append(item_code)
            continue

        category_name, kg_per_item = mapping
        category = BinCategory(category_name)
        raw_totals[category] = raw_totals.get(category, Decimal("0")) + (
            kg_per_item * Decimal(quantity)
        )

    rounded_totals = {
        category: total.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
        for category, total in raw_totals.items()
    }
    return rounded_totals, ignored_items
