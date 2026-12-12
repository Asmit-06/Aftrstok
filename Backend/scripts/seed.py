import argparse
import asyncio

from app.core.db import dispose_engine, get_session_factory
from app.modules.system.seed import restore_seed_state, seed_if_empty


async def main(*, if_empty: bool) -> None:
    # Seed the database idempotently using the shared restore_seed_state routine
    factory = get_session_factory()
    try:
        async with factory() as session:
            async with session.begin():
                if if_empty:
                    seeded = await seed_if_empty(session)
                    print("Seeded database (was empty)." if seeded else "Database already seeded; skipping.")
                else:
                    await restore_seed_state(session)
                    print("Restored seed state.")
    finally:
        await dispose_engine()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Seed LoopKitchen PostgreSQL database")
    parser.add_argument(
        "--if-empty",
        action="store_true",
        help="Only seed if kitchens table is empty",
    )
    args = parser.parse_args()
    asyncio.run(main(if_empty=args.if_empty))
