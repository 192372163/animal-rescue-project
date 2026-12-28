from sqlalchemy import create_engine
from sqlalchemy.orm import DeclarativeBase, sessionmaker

from .config import get_settings


settings = get_settings()
connect_args = {"check_same_thread": False} if settings.database_url.startswith("sqlite") else {}
engine = create_engine(settings.database_url, pool_pre_ping=True, connect_args=connect_args)
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)


class Base(DeclarativeBase):
    pass


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def ensure_sqlite_ownership_columns() -> None:
    if not settings.database_url.startswith("sqlite"):
        return
    from sqlalchemy import inspect, text

    inspector = inspect(engine)
    table_columns = {
        table: {column["name"] for column in inspector.get_columns(table)}
        for table in ("rescues", "organizations", "hospitals", "rescue_assignments")
    }
    with engine.begin() as connection:
        user_columns = {
            column["name"] for column in inspect(engine).get_columns("users")
        }
        if "profile_photo_url" not in user_columns:
            connection.execute(
                text(
                    "ALTER TABLE users ADD COLUMN profile_photo_url TEXT"
                )
            )
        if "notification_preferences" not in user_columns:
            connection.execute(
                text(
                    "ALTER TABLE users ADD COLUMN notification_preferences TEXT "
                    "NOT NULL DEFAULT '{}'"
                )
            )
        if "reporter_id" not in table_columns["rescues"]:
            connection.execute(
                text(
                    "ALTER TABLE rescues ADD COLUMN reporter_id VARCHAR(36) "
                    "REFERENCES users(id) ON DELETE SET NULL"
                )
            )
            connection.execute(
                text(
                    "CREATE INDEX IF NOT EXISTS ix_rescues_reporter_id "
                    "ON rescues (reporter_id)"
                )
            )
        if "owner_user_id" not in table_columns["organizations"]:
            connection.execute(
                text(
                    "ALTER TABLE organizations ADD COLUMN owner_user_id VARCHAR(36) "
                    "REFERENCES users(id) ON DELETE SET NULL"
                )
            )
            connection.execute(
                text(
                    "CREATE INDEX IF NOT EXISTS ix_organizations_owner_user_id "
                    "ON organizations (owner_user_id)"
                )
            )
        if "owner_user_id" not in table_columns["hospitals"]:
            connection.execute(
                text(
                    "ALTER TABLE hospitals ADD COLUMN owner_user_id VARCHAR(36) "
                    "REFERENCES users(id) ON DELETE SET NULL"
                )
            )
            connection.execute(
                text(
                    "CREATE INDEX IF NOT EXISTS ix_hospitals_owner_user_id "
                    "ON hospitals (owner_user_id)"
                )
            )
        if "hospital_id" not in table_columns["rescue_assignments"]:
            connection.execute(
                text(
                    "ALTER TABLE rescue_assignments ADD COLUMN hospital_id VARCHAR(36)"
                )
            )
            connection.execute(
                text(
                    "CREATE INDEX IF NOT EXISTS ix_rescue_assignments_hospital_id "
                    "ON rescue_assignments (hospital_id)"
                )
            )
        if "veterinarian_id" not in table_columns["rescue_assignments"]:
            connection.execute(
                text(
                    "ALTER TABLE rescue_assignments ADD COLUMN veterinarian_id VARCHAR(36)"
                )
            )
            connection.execute(
                text(
                    "CREATE INDEX IF NOT EXISTS ix_rescue_assignments_veterinarian_id "
                    "ON rescue_assignments (veterinarian_id)"
                )
            )
