from uuid import uuid4

from fastapi.testclient import TestClient

from app.core.database import SessionLocal
from app.main import app, require_role
from app.models.platform import (
    AdoptionApplication,
    AdoptionListing,
    Appointment,
    AnimalRecord,
    ChatMessage,
    Conversation,
    DonationCampaign,
    DonationRecord,
    Hospital,
    MedicalRecord,
    Notification,
    Organization,
    RescueAssignment,
    SupportTicket,
    User,
    UserRole,
    Veterinarian,
    Volunteer,
)
from app.models.rescue import Rescue, RescueStatusHistory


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


def test_veterinarian_appointment_accept_reschedule_complete_and_cross_owner_reject():
    db = SessionLocal()
    uid = f"fixture-{uuid4()}"
    user = User(
        firebase_uid=uid,
        email=f"{uid}@example.org",
        role=UserRole.VETERINARIAN,
        active=True,
    )
    db.add(user)
    db.flush()
    veterinarian = Veterinarian(
        user_id=user.id,
        verification_status="approved",
        active=True,
    )
    db.add(veterinarian)
    db.commit()
    db.refresh(veterinarian)
    app.dependency_overrides[require_role] = lambda: (
        uid,
        UserRole.VETERINARIAN,
    )
    try:
        created = client.post(
            "/api/v1/appointments",
            params={
                "animal_id": "lifecycle-animal",
                "scheduled_at": "2026-12-29T10:30:00",
                "reason": "Lifecycle assessment",
            },
        )
        assert created.status_code == 201, created.text
        appointment_id = created.json()["id"]

        accepted = client.patch(
            f"/api/v1/appointments/{appointment_id}",
            params={"status": "accepted"},
        )
        assert accepted.status_code == 200
        assert accepted.json()["status"] == "accepted"

        rescheduled = client.patch(
            f"/api/v1/appointments/{appointment_id}",
            params={
                "status": "rescheduled",
                "scheduled_at": "2026-12-30T14:00:00",
            },
        )
        assert rescheduled.status_code == 200
        assert rescheduled.json()["status"] == "rescheduled"

        completed = client.patch(
            f"/api/v1/appointments/{appointment_id}",
            params={"status": "completed"},
        )
        assert completed.status_code == 200
        assert completed.json()["status"] == "completed"

        citizen_uid, citizen = _user(db)
        app.dependency_overrides[require_role] = lambda: (
            citizen_uid,
            UserRole.CITIZEN,
        )
        forbidden = client.patch(
            f"/api/v1/appointments/{appointment_id}",
            params={"status": "cancelled"},
        )
        assert forbidden.status_code == 403
        db.delete(citizen)
        db.commit()
    finally:
        app.dependency_overrides.pop(require_role, None)
        db.query(Appointment).filter_by(animal_id="lifecycle-animal").delete()
        db.delete(veterinarian)
        db.delete(user)
        db.commit()
        db.close()


def test_unassigned_volunteer_cannot_update_rescue_status():
    db = SessionLocal()
    volunteer_uid, volunteer_user = _user(db, UserRole.VOLUNTEER)
    volunteer = Volunteer(
        user_id=volunteer_user.id,
        available=True,
        verification_status="approved",
    )
    db.add(volunteer)
    rescue = Rescue(
        public_id=f"PS-UNASSIGNED-{uuid4().hex[:8].upper()}",
        animal="Cat",
        emergency="Controlled unassigned rescue",
    )
    db.add(rescue)
    db.commit()
    db.refresh(rescue)
    app.dependency_overrides[require_role] = lambda: (
        volunteer_uid,
        UserRole.VOLUNTEER,
    )
    try:
        forbidden = client.patch(
            f"/api/v1/rescues/{rescue.id}/status",
            json={"status": "EN_ROUTE"},
        )
        assert forbidden.status_code == 403
    finally:
        app.dependency_overrides.pop(require_role, None)
        db.query(RescueStatusHistory).filter_by(rescue_id=rescue.id).delete()
        db.delete(rescue)
        db.delete(volunteer)
        db.delete(volunteer_user)
        db.commit()
        db.close()


def test_cross_role_rescue_clinical_lifecycle():
    db = SessionLocal()
    ngo_uid, ngo = _user(db, UserRole.NGO)
    volunteer_uid, volunteer_user = _user(db, UserRole.VOLUNTEER)
    hospital_uid, hospital_user = _user(db, UserRole.HOSPITAL)
    vet_uid, vet_user = _user(db, UserRole.VETERINARIAN)
    citizen_uid, citizen = _user(db, UserRole.CITIZEN)

    organization = Organization(
        name=f"Lifecycle NGO {uuid4()}",
        organization_type="ngo",
        owner_user_id=ngo.id,
        verification_status="approved",
        active=True,
    )
    db.add(organization)
    volunteer = Volunteer(
        user_id=volunteer_user.id,
        organization_id=None,
        available=True,
        verification_status="approved",
    )
    db.add(volunteer)
    veterinarian = Veterinarian(
        user_id=vet_user.id,
        verification_status="approved",
        active=True,
    )
    db.add(veterinarian)
    hospital = Hospital(
        owner_user_id=hospital_user.id,
        name=f"Lifecycle Hospital {uuid4()}",
        verification_status="approved",
        active=True,
    )
    db.add(hospital)
    rescue = Rescue(
        public_id=f"PS-LIFE-{uuid4().hex[:8].upper()}",
        reporter_id=citizen.id,
        animal="Dog",
        emergency="Controlled lifecycle fixture",
    )
    db.add(rescue)
    db.commit()
    db.refresh(organization)
    db.refresh(volunteer)
    db.refresh(veterinarian)
    db.refresh(hospital)
    db.refresh(rescue)
    animal = None

    try:
        app.dependency_overrides[require_role] = lambda: (ngo_uid, UserRole.NGO)
        accepted = client.post(
            f"/api/v1/rescues/{rescue.id}/accept",
            params={"organization_id": organization.id},
        )
        assert accepted.status_code == 200, accepted.text

        assigned = client.post(
            f"/api/v1/rescues/{rescue.id}/assign-volunteer",
            params={"volunteer_id": volunteer.id},
        )
        assert assigned.status_code == 200, assigned.text

        app.dependency_overrides[require_role] = lambda: (
            volunteer_uid,
            UserRole.VOLUNTEER,
        )
        for status in ("EN_ROUTE", "ARRIVED", "RESCUED", "HOSPITAL_ADMITTED"):
            updated = client.patch(
                f"/api/v1/rescues/{rescue.id}/status",
                json={"status": status},
            )
            assert updated.status_code == 200, updated.text

        app.dependency_overrides[require_role] = lambda: (
            hospital_uid,
            UserRole.HOSPITAL,
        )
        clinical = client.post(
            f"/api/v1/rescues/{rescue.id}/clinical-assignment",
            params={
                "hospital_id": hospital.id,
                "veterinarian_id": veterinarian.id,
            },
        )
        assert clinical.status_code == 200, clinical.text

        treatment = client.patch(
            f"/api/v1/rescues/{rescue.id}/status",
            json={"status": "UNDER_TREATMENT", "note": "Controlled admission"},
        )
        assert treatment.status_code == 200, treatment.text

        app.dependency_overrides[require_role] = lambda: (vet_uid, UserRole.VETERINARIAN)
        animal = AnimalRecord(
            rescue_id=rescue.id,
            animal_type="Dog",
            name="Lifecycle fixture",
        )
        db.add(animal)
        db.commit()
        db.refresh(animal)
        record = client.post(
            "/api/v1/medical-records",
            params={
                "animal_id": animal.id,
                "diagnosis": "Controlled injury",
                "treatment": "Controlled wound care",
                "hospital_id": hospital.id,
            },
        )
        assert record.status_code == 201, record.text
        record_id = record.json()["id"]
        updated_record = client.patch(
            f"/api/v1/medical-records/{record_id}",
            params={
                "recovery_status": "recovering",
                "discharged": False,
            },
        )
        assert updated_record.status_code == 200, updated_record.text
        db.refresh(rescue)
        assert rescue.status.value == "UNDER_TREATMENT"
        history = client.get(f"/api/v1/rescues/{rescue.id}/history")
        assert history.status_code == 200, history.text
        recorded_statuses = [item["status"] for item in history.json()]
        assert "EN_ROUTE" in recorded_statuses
        assert "ARRIVED" in recorded_statuses
        assert "RESCUED" in recorded_statuses
        assert "HOSPITAL_ADMITTED" in recorded_statuses
        assert "UNDER_TREATMENT" in recorded_statuses
    finally:
        app.dependency_overrides.pop(require_role, None)
        animal_ids = [
            item.id
            for item in db.query(AnimalRecord).filter_by(rescue_id=rescue.id).all()
        ]
        if animal_ids:
            db.query(MedicalRecord).filter(
                MedicalRecord.animal_id.in_(animal_ids)
            ).delete(synchronize_session=False)
        db.query(AnimalRecord).filter_by(rescue_id=rescue.id).delete()
        db.query(RescueAssignment).filter_by(rescue_id=rescue.id).delete()
        db.query(RescueStatusHistory).filter_by(rescue_id=rescue.id).delete()
        db.delete(rescue)
        db.delete(hospital)
        db.delete(veterinarian)
        db.delete(volunteer)
        db.delete(organization)
        db.delete(citizen)
        db.delete(hospital_user)
        db.delete(vet_user)
        db.delete(volunteer_user)
        db.delete(ngo)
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
        rejected = client.patch(
            f"/api/v1/appointments/{created.json()['id']}",
            params={"status": "rejected", "reason": "Veterinarian unavailable"},
        )
        assert rejected.status_code == 200
        assert rejected.json()["status"] == "rejected"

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


def test_adoption_application_ngo_approval_workflow():
    db = SessionLocal()
    ngo_uid, ngo = _user(db, UserRole.NGO)
    citizen_uid, citizen = _user(db, UserRole.CITIZEN)
    organization = Organization(
        name=f"Approval NGO {uuid4()}",
        organization_type="ngo",
        owner_user_id=ngo.id,
        verification_status="approved",
        active=True,
    )
    db.add(organization)
    db.commit()
    db.refresh(organization)
    listing = AdoptionListing(
        title=f"Approval fixture {uuid4()}",
        animal_type="Dog",
        description="Controlled adoption listing",
        organization_id=organization.id,
        available=True,
    )
    db.add(listing)
    db.commit()
    db.refresh(listing)
    app.dependency_overrides[require_role] = lambda: (citizen_uid, UserRole.CITIZEN)
    try:
        submitted = client.post(
            f"/api/v1/adoptions/{listing.id}/applications",
            params={"message": "I can provide a safe home"},
        )
        assert submitted.status_code == 201, submitted.text
        application_id = submitted.json()["id"]

        app.dependency_overrides[require_role] = lambda: (ngo_uid, UserRole.NGO)
        approved = client.patch(
            f"/api/v1/adoption-applications/{application_id}",
            params={"status": "approved"},
        )
        assert approved.status_code == 200
        assert approved.json()["status"] == "approved"

        completed = client.patch(
            f"/api/v1/adoption-applications/{application_id}",
            params={"status": "completed"},
        )
        assert completed.status_code == 200
        db.refresh(listing)
        assert listing.available is False
    finally:
        app.dependency_overrides.pop(require_role, None)
        db.query(AdoptionApplication).filter_by(listing_id=listing.id).delete()
        db.delete(listing)
        db.delete(organization)
        db.delete(citizen)
        db.delete(ngo)
        db.commit()
        db.close()


def test_donation_test_order_and_owner_history():
    db = SessionLocal()
    uid, user = _user(db)
    campaign = DonationCampaign(
        title=f"Test campaign {uuid4()}",
        target_amount=10000,
        raised_amount=0,
        active=True,
    )
    db.add(campaign)
    db.commit()
    db.refresh(campaign)
    app.dependency_overrides[require_role] = lambda: (uid, UserRole.CITIZEN)
    try:
        ordered = client.post(
            f"/api/v1/donation-campaigns/{campaign.id}/orders",
            params={"amount": 250},
        )
        assert ordered.status_code == 201, ordered.text
        assert ordered.json()["upi_id"] == "9949881730-2@ybl"
        assert ordered.json()["payment_confirmed"] is False
        assert ordered.json()["order_id"].startswith("upi_intent_")

        history = client.get("/api/v1/donations")
        assert history.status_code == 200
        assert any(
            item["amount"] == 250
            and item["status"] == "created"
            for item in history.json()
        )
    finally:
        app.dependency_overrides.pop(require_role, None)
        db.query(DonationRecord).filter_by(campaign_id=campaign.id).delete()
        db.delete(campaign)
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
