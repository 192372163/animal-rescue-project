from uuid import uuid4

from fastapi.testclient import TestClient

from app.core.database import SessionLocal
from app.main import app, require_role
from app.models.platform import (
    AdoptionApplication,
    AdoptionListing,
    Appointment,
    ChatMessage,
    Conversation,
    Hospital,
    Notification,
    Organization,
    SupportTicket,
    User,
    UserRole,
    Veterinarian,
    Volunteer,
)
from app.models.rescue import Rescue


client = TestClient(app)


def test_veterinarian_appointment_create_and_list():
    db = SessionLocal()
    uid = f"fixture-{uuid4()}"
    user = User(firebase_uid=uid, email=f"{uid}@example.org", role=UserRole.VETERINARIAN, active=True)
    db.add(user)
    db.flush()
    veterinarian = Veterinarian(user_id=user.id, verification_status="approved")
    db.add(veterinarian)
    db.commit()
    db.refresh(veterinarian)
    app.dependency_overrides[require_role] = lambda: (uid, UserRole.VETERINARIAN)
    try:
        created = client.post(
            "/api/v1/appointments",
            params={
                "animal_id": "controlled-animal",
                "scheduled_at": "2026-12-29T10:30:00",
                "reason": "Controlled follow-up",
            },
        )
        assert created.status_code == 201, created.text
        listed = client.get("/api/v1/appointments")
        assert listed.status_code == 200
        assert any(item["reason"] == "Controlled follow-up" for item in listed.json())
    finally:
        app.dependency_overrides.pop(require_role, None)
        db.query(Appointment).filter_by(animal_id="controlled-animal").delete()
        db.delete(veterinarian)
        db.delete(user)
        db.commit()
        db.close()


def test_hospital_appointment_create_and_owner_isolation():
    db = SessionLocal()
    vet_uid = f"fixture-{uuid4()}"
    vet_user = User(
        firebase_uid=vet_uid,
        email=f"{vet_uid}@example.org",
        role=UserRole.VETERINARIAN,
        active=True,
    )
    db.add(vet_user)
    db.flush()
    veterinarian = Veterinarian(
        user_id=vet_user.id,
        verification_status="approved",
        active=True,
    )
    db.add(veterinarian)

    hospital_uid = f"fixture-{uuid4()}"
    hospital_user = User(
        firebase_uid=hospital_uid,
        email=f"{hospital_uid}@example.org",
        role=UserRole.HOSPITAL,
        active=True,
    )
    db.add(hospital_user)
    db.flush()
    hospital = Hospital(
        owner_user_id=hospital_user.id,
        name=f"Fixture hospital {uuid4()}",
        verification_status="approved",
        active=True,
    )
    db.add(hospital)
    db.commit()
    db.refresh(veterinarian)
    db.refresh(hospital)
    citizen_uid, citizen = _user(db)

    app.dependency_overrides[require_role] = lambda: (hospital_uid, UserRole.HOSPITAL)
    try:
        created = client.post(
            "/api/v1/appointments",
            params={
                "animal_id": "hospital-controlled-animal",
                "scheduled_at": "2026-12-29T11:30:00",
                "reason": "Hospital referral",
                "veterinarian_id": veterinarian.id,
            },
        )
        assert created.status_code == 201, created.text

        listed = client.get("/api/v1/appointments")
        assert listed.status_code == 200
        assert any(
            item["reason"] == "Hospital referral"
            and item["hospital_id"] == hospital.id
            for item in listed.json()
        )

        app.dependency_overrides[require_role] = lambda: (citizen_uid, UserRole.CITIZEN)
        forbidden = client.get("/api/v1/appointments")
        assert forbidden.status_code == 403
    finally:
        app.dependency_overrides.pop(require_role, None)
        db.query(Appointment).filter_by(animal_id="hospital-controlled-animal").delete()
        db.delete(hospital)
        db.delete(hospital_user)
        db.delete(veterinarian)
        db.delete(vet_user)
        db.delete(citizen)
        db.commit()
        db.close()


def _user(db, role=UserRole.CITIZEN):
    uid = f"fixture-{uuid4()}"
    user = User(
        firebase_uid=uid,
        email=f"{uid}@example.org",
        role=role,
        active=True,
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    return uid, user


def test_support_ticket_create_list_and_owner_isolation():
    db = SessionLocal()
    uid, user = _user(db)
    app.dependency_overrides[require_role] = lambda: (uid, UserRole.CITIZEN)
    try:
        created = client.post(
            "/api/v1/support-tickets",
            params={
                "subject": "Controlled test ticket",
                "message": "Fixture support request",
            },
        )
        assert created.status_code == 201, created.text
        listed = client.get("/api/v1/support-tickets")
        assert listed.status_code == 200
        assert any(
            ticket["subject"] == "Controlled test ticket"
            for ticket in listed.json()
        )
    finally:
        app.dependency_overrides.pop(require_role, None)
        db.query(SupportTicket).filter_by(user_id=user.id).delete()
        db.delete(user)
        db.commit()
        db.close()


def test_notification_persistence_read_and_read_all():
    db = SessionLocal()
    uid, user = _user(db)
    notification = Notification(
        recipient_id=user.id,
        title="Controlled notification",
        body="Fixture notification",
        category="test",
    )
    db.add(notification)
    db.commit()
    db.refresh(notification)
    app.dependency_overrides[require_role] = lambda: (uid, UserRole.CITIZEN)
    try:
        listed = client.get("/api/v1/notifications")
        assert listed.status_code == 200
        item = next(
            item for item in listed.json() if item["id"] == notification.id
        )
        assert item["read"] is False

        read = client.patch(f"/api/v1/notifications/{notification.id}/read")
        assert read.status_code == 200
        db.refresh(notification)
        assert notification.read is True

        second = Notification(
            recipient_id=user.id,
            title="Second notification",
            body="Fixture notification",
            category="test",
        )
        db.add(second)
        db.commit()
        read_all = client.patch("/api/v1/notifications/read-all")
        assert read_all.status_code == 200
        db.refresh(second)
        assert second.read is True
    finally:
        app.dependency_overrides.pop(require_role, None)
        db.query(Notification).filter_by(recipient_id=user.id).delete()
        db.delete(user)
        db.commit()
        db.close()


def test_adoption_application_duplicate_prevention():
    db = SessionLocal()
    uid, user = _user(db)
    organization = Organization(
        name=f"Fixture adoption organization {uuid4()}",
        organization_type="ngo",
        verification_status="approved",
        active=True,
    )
    db.add(organization)
    db.commit()
    db.refresh(organization)
    listing = AdoptionListing(
        title="Fixture adoption animal",
        animal_type="Dog",
        description="Controlled test listing",
        organization_id=organization.id,
        available=True,
    )
    db.add(listing)
    db.commit()
    db.refresh(listing)
    app.dependency_overrides[require_role] = lambda: (uid, UserRole.CITIZEN)
    try:
        first = client.post(
            f"/api/v1/adoptions/{listing.id}/applications",
            params={"message": "Please consider this application"},
        )
        assert first.status_code == 201
        duplicate = client.post(
            f"/api/v1/adoptions/{listing.id}/applications",
            params={"message": "Duplicate application"},
        )
        assert duplicate.status_code == 409
        assert db.query(AdoptionApplication).filter_by(
            listing_id=listing.id,
            applicant_id=user.id,
        ).count() == 1
    finally:
        app.dependency_overrides.pop(require_role, None)
        db.query(AdoptionApplication).filter_by(listing_id=listing.id).delete()
        db.delete(listing)
        db.delete(organization)
        db.delete(user)
        db.commit()
        db.close()


def test_rescue_conversation_participants_and_messages():
    db = SessionLocal()
    uid, user = _user(db)
    _, participant = _user(db)
    rescue = Rescue(
        public_id=f"PS-{uuid4().hex[:8].upper()}",
        animal="Dog",
        emergency="Controlled fixture",
    )
    db.add(rescue)
    db.commit()
    db.refresh(rescue)
    app.dependency_overrides[require_role] = lambda: (uid, UserRole.CITIZEN)
    try:
        created = client.post(
            "/api/v1/conversations",
            params={"rescue_id": rescue.id},
            json=[user.id, participant.id],
        )
        assert created.status_code == 201, created.text
        conversation_id = created.json()["id"]

        sent = client.post(
            f"/api/v1/conversations/{conversation_id}/messages",
            params={"body": "Controlled conversation message"},
        )
        assert sent.status_code == 201
        messages = client.get(
            f"/api/v1/conversations/{conversation_id}/messages"
        )
        assert messages.status_code == 200
        assert any(
            message["body"] == "Controlled conversation message"
            for message in messages.json()
        )
    finally:
        app.dependency_overrides.pop(require_role, None)
        db.query(ChatMessage).filter(
            ChatMessage.conversation_id.in_(
                [item.id for item in db.query(Conversation).filter_by(rescue_id=rescue.id).all()]
            )
        ).delete(synchronize_session=False)
        db.query(Conversation).filter_by(rescue_id=rescue.id).delete()
        db.delete(rescue)
        db.delete(participant)
        db.delete(user)
        db.commit()
        db.close()


def test_citizen_can_submit_pending_professional_applications():
    db = SessionLocal()
    uid, user = _user(db)
    app.dependency_overrides[require_role] = lambda: (uid, UserRole.CITIZEN)
    organization = None
    hospital = None
    try:
        volunteer = client.post("/api/v1/volunteers")
        assert volunteer.status_code == 201
        assert volunteer.json()["verification_status"] == "pending"

        veterinarian = client.post("/api/v1/veterinarians")
        assert veterinarian.status_code == 201
        assert veterinarian.json()["verification_status"] == "pending"

        organization = client.post(
            "/api/v1/organizations",
            params={
                "name": f"Fixture NGO {uuid4()}",
                "organization_type": "ngo",
            },
        )
        assert organization.status_code == 201
        assert organization.json()["verification_status"] == "pending"

        hospital = client.post(
            "/api/v1/hospitals",
            params={"name": f"Fixture Hospital {uuid4()}"},
        )
        assert hospital.status_code == 201
        assert hospital.json()["verification_status"] == "pending"
    finally:
        app.dependency_overrides.pop(require_role, None)
        db.query(Volunteer).filter_by(user_id=user.id).delete()
        db.query(Veterinarian).filter_by(user_id=user.id).delete()
        db.query(Hospital).filter_by(owner_user_id=user.id).delete()
        db.query(Organization).filter_by(owner_user_id=user.id).delete()
        db.query(User).filter_by(id=user.id).delete()
        db.commit()
        db.close()
