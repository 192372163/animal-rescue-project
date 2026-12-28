from uuid import uuid4

from fastapi.testclient import TestClient

from app.main import app, require_administrator, require_role
from app.core.database import SessionLocal
from app.models.platform import (
    AuditLog,
    Notification,
    Organization,
    RescueAssignment,
    User,
    UserRole,
    Volunteer,
)
from app.models.rescue import Rescue, RescueStatus, RescueStatusHistory

client = TestClient(app)


def test_admin_user_listing_and_access_update_are_audited():
    db = SessionLocal()
    user = User(
        firebase_uid=f"firebase-{uuid4()}",
        email=f"admin-user-{uuid4()}@example.org",
        display_name="Test account",
        role=UserRole.CITIZEN,
    )
    db.add(user)
    db.commit()
    user_id = user.id
    app.dependency_overrides[require_administrator] = (
        lambda: ("admin-uid", UserRole.ADMINISTRATOR)
    )
    try:
        listed = client.get(
            "/api/v1/admin/users",
            params={"q": "Test account", "limit": 1},
        )
        assert listed.status_code == 200
        assert listed.json()["total"] >= 1
        assert any(item["id"] == user_id for item in listed.json()["items"])

        updated = client.patch(
            f"/api/v1/admin/users/{user_id}",
            json={"active": False},
        )
        assert updated.status_code == 200
        assert updated.json()["active"] is False
        assert updated.json()["role"] == "citizen"
        assert (
            db.query(AuditLog)
            .filter_by(
                action="user.access_updated",
                resource_id=user_id,
                actor_id="admin-uid",
            )
            .count()
            == 1
        )
    finally:
        app.dependency_overrides.pop(require_administrator, None)
        db.query(AuditLog).filter_by(resource_id=user_id).delete()
        db.query(User).filter_by(id=user_id).delete()
        db.commit()
        db.close()


def test_admin_user_api_rejects_non_admin_role():
    app.dependency_overrides[require_role] = lambda: ("citizen-uid", UserRole.CITIZEN)
    try:
        response = client.get("/api/v1/admin/users")
        assert response.status_code == 403
    finally:
        app.dependency_overrides.pop(require_role, None)


def test_admin_api_cannot_grant_admin_role():
    db = SessionLocal()
    user = User(email=f"not-admin-{uuid4()}@example.org")
    db.add(user)
    db.commit()
    app.dependency_overrides[require_administrator] = (
        lambda: ("admin-uid", UserRole.ADMINISTRATOR)
    )
    try:
        response = client.patch(
            f"/api/v1/admin/users/{user.id}",
            json={"role": "administrator"},
        )
        assert response.status_code == 422
        db.refresh(user)
        assert user.role == UserRole.CITIZEN
    finally:
        app.dependency_overrides.pop(require_administrator, None)
        db.delete(user)
        db.commit()
        db.close()


def test_volunteer_verification_updates_role_notification_and_audit():
    db = SessionLocal()
    user = User(
        firebase_uid=f"firebase-{uuid4()}",
        email=f"volunteer-{uuid4()}@example.org",
        role=UserRole.CITIZEN,
    )
    db.add(user)
    db.commit()
    volunteer = Volunteer(user_id=user.id)
    db.add(volunteer)
    db.commit()
    user_id = user.id
    volunteer_id = volunteer.id
    app.dependency_overrides[require_administrator] = (
        lambda: ("admin-uid", UserRole.ADMINISTRATOR)
    )
    try:
        response = client.patch(
            f"/api/v1/admin/verifications/volunteer/{volunteer_id}",
            json={"status": "approved"},
        )
        assert response.status_code == 200
        db.refresh(user)
        assert user.role == UserRole.VOLUNTEER
        assert db.query(Notification).filter_by(recipient_id=user_id).count() == 1
        assert (
            db.query(AuditLog)
            .filter_by(
                action="verification.reviewed",
                resource_id=volunteer_id,
                actor_id="admin-uid",
            )
            .count()
            == 1
        )
    finally:
        app.dependency_overrides.pop(require_administrator, None)
        db.query(Notification).filter_by(recipient_id=user_id).delete()
        db.query(AuditLog).filter_by(resource_id=volunteer_id).delete()
        db.query(Volunteer).filter_by(id=volunteer_id).delete()
        db.query(User).filter_by(id=user_id).delete()
        db.commit()
        db.close()


def test_admin_activity_returns_database_backed_sections():
    app.dependency_overrides[require_administrator] = (
        lambda: ("admin-uid", UserRole.ADMINISTRATOR)
    )
    try:
        response = client.get("/api/v1/admin/activity")
        assert response.status_code == 200
        assert set(response.json()) == {
            "recent_activities",
            "pending_approvals",
            "unresolved_rescues",
        }
        assert all(isinstance(value, list) for value in response.json().values())
    finally:
        app.dependency_overrides.pop(require_administrator, None)


def test_admin_rescue_management_uses_verified_available_responders():
    db = SessionLocal()
    user = User(
        firebase_uid=f"firebase-{uuid4()}",
        email=f"responder-{uuid4()}@example.org",
        display_name="Available responder",
        role=UserRole.VOLUNTEER,
    )
    organization = Organization(
        name=f"Verified NGO {uuid4()}",
        organization_type="ngo",
        verification_status="approved",
        active=True,
    )
    rescue = Rescue(
        public_id=f"PS-{uuid4().hex[:8].upper()}",
        animal="Cat",
        emergency="Injured",
        status=RescueStatus.ACCEPTED,
    )
    db.add_all([user, organization, rescue])
    db.commit()
    volunteer = Volunteer(
        user_id=user.id,
        available=True,
        verification_status="approved",
    )
    db.add(volunteer)
    db.commit()
    user_id = user.id
    organization_id = organization.id
    rescue_id = rescue.id
    volunteer_id = volunteer.id
    app.dependency_overrides[require_administrator] = (
        lambda: ("admin-uid", UserRole.ADMINISTRATOR)
    )
    app.dependency_overrides[require_role] = (
        lambda: ("admin-uid", UserRole.ADMINISTRATOR)
    )
    try:
        listing = client.get(
            "/api/v1/admin/rescues",
            params={"q": rescue.public_id},
        )
        assert listing.status_code == 200
        item = listing.json()["items"][0]
        assert item["reporter"] is None
        assert any(
            responder["id"] == volunteer_id
            for responder in listing.json()["eligible_responders"]
        )

        assigned = client.patch(
            f"/api/v1/admin/rescues/{rescue_id}/assignment",
            json={
                "organization_id": organization_id,
                "volunteer_id": volunteer_id,
            },
        )
        assert assigned.status_code == 200
        db.refresh(rescue)
        assert rescue.status == RescueStatus.VOLUNTEER_ASSIGNED
        assert (
            db.query(RescueAssignment)
            .filter_by(rescue_id=rescue_id, volunteer_id=volunteer_id)
            .count()
            == 1
        )
        assert (
            db.query(Notification)
            .filter_by(recipient_id=user_id, category="rescue")
            .count()
            == 1
        )

        cancelled_without_reason = client.patch(
            f"/api/v1/rescues/{rescue_id}/status",
            json={"status": "CANCELLED"},
        )
        assert cancelled_without_reason.status_code == 422
        cancelled = client.patch(
            f"/api/v1/rescues/{rescue_id}/status",
            json={"status": "CANCELLED", "note": "Duplicate report"},
        )
        assert cancelled.status_code == 200
        latest_history = (
            db.query(RescueStatusHistory)
            .filter_by(rescue_id=rescue_id, status=RescueStatus.CANCELLED)
            .one()
        )
        assert latest_history.changed_by == "admin-uid"
        assert latest_history.note == "Duplicate report"
    finally:
        app.dependency_overrides.pop(require_administrator, None)
        app.dependency_overrides.pop(require_role, None)
        db.query(Notification).filter_by(recipient_id=user_id).delete()
        db.query(AuditLog).filter_by(resource_id=rescue_id).delete()
        db.query(RescueStatusHistory).filter_by(rescue_id=rescue_id).delete()
        db.query(RescueAssignment).filter_by(rescue_id=rescue_id).delete()
        db.query(Rescue).filter_by(id=rescue_id).delete()
        db.query(Volunteer).filter_by(id=volunteer_id).delete()
        db.query(Organization).filter_by(id=organization_id).delete()
        db.query(User).filter_by(id=user_id).delete()
        db.commit()
        db.close()
