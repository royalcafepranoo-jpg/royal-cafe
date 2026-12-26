"""Container entrypoint: apply migrations, then serve the API.

Both run in one process. As two commands, each start-up loaded Python and the
application's libraries twice, which is slow on a small instance.
"""

import os
from pathlib import Path

import uvicorn

from alembic import command
from alembic.config import Config

BACKEND_DIR = Path(__file__).resolve().parent.parent


def run_migrations() -> None:
    """Upgrade the database to the latest revision; raises if that fails."""
    # No ini file here: its logging section would override the app's JSON logs.
    config = Config()
    config.set_main_option("script_location", str(BACKEND_DIR / "alembic"))
    command.upgrade(config, "head")


def main() -> None:
    run_migrations()
    uvicorn.run("app.main:app", host="0.0.0.0", port=int(os.environ.get("PORT", "8000")))


if __name__ == "__main__":
    main()
