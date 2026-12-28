import pytest
from sqlalchemy import create_engine, func, select
from sqlalchemy.orm import Session

from app.core.database import Base
from app.models.platform import AuditLog, User, UserRole
from app.scripts.provision_admin import provision_backend_admin


@pytest.fixture
def db():
    engine = create_engine("sqlite://")
    Base.metadata.create_all(engine)
    with Session(engine) as session:
        yield session
    engine.dispose()


def test_provision_admin_upgrades_existing_profile_and_audits(db):
    profile = User(
        firebase_uid="firebase-user-1",
        email="admin@example.org",
        display_name="Existing user",
    )
    db.add(profile)
    db.commit()

    provisioned = provision_backend_admin(
        db,
        firebase_uid="firebase-user-1",
        email="admin@example.org",
        display_name="Existing user",
        operator="ticket-42",
    )

    assert provisioned.id == profile.id
    assert provisioned.role == UserRole.ADMINISTRATOR
    audit = db.scalar(select(AuditLog))
    assert audit is not None
    assert audit.actor_id == "local-cli:ticket-42"
    assert audit.action == "administrator.provisioned"


def test_provision_admin_refuses_conflicting_firebase_identity(db):
    db.add(
        User(
            firebase_uid="firebase-user-1",
            email="admin@example.org",
        )
    )
    db.commit()

    with pytest.raises(ValueError, match="different Firebase UID"):
        provision_backend_admin(
            db,
            firebase_uid="firebase-user-2",
            email="admin@example.org",
            display_name=None,
            operator="ticket-43",
        )

    assert db.scalar(select(func.count()).select_from(AuditLog)) == 0
