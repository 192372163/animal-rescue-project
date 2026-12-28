from fastapi.testclient import TestClient
from uuid import uuid4
from app import main as main_module
from app.main import app, require_administrator, require_role, settings
from app.core.database import SessionLocal
from app.models.platform import (
    DonationRecord,
    Organization,
    PushDeviceToken,
    User,
    UserRole,
)

client = TestClient(app)


def test_create_and_get_rescue():
    response = client.post(
        "/api/v1/rescues",
        json={"animal": "Dog", "emergency": "Road accident", "location_text": "Test landmark"},
        headers={"Idempotency-Key": "test-unique-rescue-1"},
    )
    assert response.status_code == 201
    data = response.json()
    assert data["animal"] == "Dog"
    assert data["status"] == "SUBMITTED"

    same = client.post(
        "/api/v1/rescues",
        json={"animal": "Cat", "emergency": "Other"},
        headers={"Idempotency-Key": "test-unique-rescue-1"},
    )
    assert same.json()["id"] == data["id"]


def test_duplicate_rescue_is_rejected_by_invalid_payload():
    response = client.post(
        "/api/v1/rescues",
        json={"animal": "", "emergency": ""},
    )
    assert response.status_code == 422


def test_rescue_history_is_created():
    created = client.post(
        "/api/v1/rescues",
        json={"animal": "Cat", "emergency": "Trapped"},
        headers={"Idempotency-Key": "test-history-1"},
    )
    rescue_id = created.json()["id"]
    history = client.get(f"/api/v1/rescues/{rescue_id}/history")
    assert history.status_code == 200
    assert history.json()[0]["status"] == "SUBMITTED"


def test_assignment_requires_authenticated_role():
    created = client.post(
        "/api/v1/rescues",
        json={"animal": "Cow", "emergency": "Injury"},
        headers={"Idempotency-Key": "test-assignment-1"},
    )
    rescue_id = created.json()["id"]
    response = client.post(
        f"/api/v1/rescues/{rescue_id}/accept",
        params={"organization_id": "org-1"},
    )
    assert response.status_code == 401


def test_adoption_public_list_is_empty_or_valid():
    response = client.get("/api/v1/adoptions")
    assert response.status_code == 200
    assert isinstance(response.json(), list)


def test_geocoding_uses_configured_provider(monkeypatch):
    import app.main as main_module

    observed = {}

    class ProviderResponse:
        def raise_for_status(self):
            return None

        def json(self):
            return [
                {
                    "lat": "17.385",
                    "lon": "78.4867",
                    "display_name": "Hyderabad, Telangana, India",
                }
            ]

    class ProviderClient:
        def __init__(self, *, timeout):
            assert timeout == 10

        async def __aenter__(self):
            return self

        async def __aexit__(self, *_):
            return None

        async def get(self, url, *, params, headers):
            observed.update(url=url, params=params, headers=headers)
            return ProviderResponse()

    monkeypatch.setattr(
        main_module.settings,
        "geocoding_provider_url",
        "https://nominatim.openstreetmap.org",
    )
    monkeypatch.setattr(main_module.httpx, "AsyncClient", ProviderClient)

    response = client.get("/api/v1/geocoding/search", params={"q": "Hyderabad"})

    assert response.status_code == 200
    assert response.json() == [
        {
            "latitude": 17.385,
            "longitude": 78.4867,
            "display_name": "Hyderabad, Telangana, India",
        }
    ]
    assert observed["url"] == "https://nominatim.openstreetmap.org/search"
    assert observed["params"] == {
        "format": "jsonv2",
        "q": "Hyderabad",
        "limit": 5,
    }
    assert "PawSOS" in observed["headers"]["User-Agent"]


def test_geocoding_reports_missing_provider(monkeypatch):
    import app.main as main_module

    monkeypatch.setattr(main_module.settings, "geocoding_provider_url", "")
    response = client.get("/api/v1/geocoding/search", params={"q": "Hyderabad"})
    assert response.status_code == 503


def test_routing_returns_normalized_route_geometry(monkeypatch):
    import app.main as main_module

    observed = {}

    class ProviderResponse:
        def raise_for_status(self):
            return None

        def json(self):
            return {
                "routes": [
                    {
                        "geometry": {
                            "coordinates": [
                                [78.4867, 17.385],
                                [78.5, 17.4],
                            ]
                        },
                        "distance": 2400,
                        "duration": 500,
                    }
                ]
            }

    class ProviderClient:
        def __init__(self, *, timeout):
            assert timeout == 10

        async def __aenter__(self):
            return self

        async def __aexit__(self, *_):
            return None

        async def get(self, url, *, params, headers):
            observed.update(url=url, params=params, headers=headers)
            return ProviderResponse()

    monkeypatch.setattr(
        main_module.settings,
        "routing_provider_url",
        "https://router.project-osrm.org",
    )
    monkeypatch.setattr(main_module.httpx, "AsyncClient", ProviderClient)

    response = client.get(
        "/api/v1/routing/route",
        params={
            "origin_latitude": 17.385,
            "origin_longitude": 78.4867,
            "destination_latitude": 17.4,
            "destination_longitude": 78.5,
        },
    )

    assert response.status_code == 200
    assert response.json() == {
        "coordinates": [
            {"latitude": 17.385, "longitude": 78.4867},
            {"latitude": 17.4, "longitude": 78.5},
        ],
        "distance_meters": 2400,
        "duration_seconds": 500,
    }
    assert observed["url"] == (
        "https://router.project-osrm.org/route/v1/driving/"
        "78.4867,17.385;78.5,17.4"
    )
    assert observed["params"] == {
        "overview": "full",
        "geometries": "geojson",
        "steps": "false",
    }
    assert "PawSOS" in observed["headers"]["User-Agent"]


def test_routing_rejects_invalid_coordinates():
    response = client.get(
        "/api/v1/routing/route",
        params={
            "origin_latitude": 91,
            "origin_longitude": 78.4867,
            "destination_latitude": 17.4,
            "destination_longitude": 78.5,
        },
    )
    assert response.status_code == 422


def test_routing_reports_missing_provider(monkeypatch):
    import app.main as main_module

    monkeypatch.setattr(main_module.settings, "routing_provider_url", "")
    response = client.get(
        "/api/v1/routing/route",
        params={
            "origin_latitude": 17.385,
            "origin_longitude": 78.4867,
            "destination_latitude": 17.4,
            "destination_longitude": 78.5,
        },
    )
    assert response.status_code == 503


def test_flutter_web_origin_is_allowed_by_cors():
    response = client.options(
        "/api/v1/rescues",
        headers={
            "Origin": "http://localhost:3000",
            "Access-Control-Request-Method": "POST",
            "Access-Control-Request-Headers": "content-type,idempotency-key",
        },
    )
    assert response.status_code == 200
    assert response.headers["access-control-allow-origin"] == "http://localhost:3000"


def test_saved_location_rejects_invalid_coordinates():
    uid = f"test-user-{uuid4()}"
    db = SessionLocal()
    user = User(firebase_uid=uid, email=f"{uid}@example.test")
    db.add(user)
    db.commit()
    try:
        app.dependency_overrides[require_role] = lambda: (uid, UserRole.CITIZEN)
        response = client.post(
            "/api/v1/saved-locations",
            params={"label": "Invalid", "latitude": 91, "longitude": 12},
        )
        assert response.status_code == 422
    finally:
        app.dependency_overrides.pop(require_role, None)
        db.delete(user)
        db.commit()
        db.close()


def test_chat_rejects_unauthorized_sender():
    rescue = client.post(
        "/api/v1/rescues",
        json={"animal": "Dog", "emergency": "Trapped"},
        headers={"Idempotency-Key": "test-chat-authorization"},
    )
    conversation = client.post(
        "/api/v1/conversations",
        json=["citizen-1", "volunteer-1"],
        params={
            "rescue_id": rescue.json()["id"],
            "requester_id": "citizen-1",
        },
    )
    assert conversation.status_code == 401
    message = client.post(
        "/api/v1/conversations/test-conversation/messages",
        params={"sender_id": "outsider", "body": "secret"},
    )
    assert message.status_code == 401


def test_push_token_registration_requires_firebase_authentication():
    response = client.post(
        "/api/v1/notifications/device-token",
        json={"token": "test-token", "platform": "android"},
    )
    assert response.status_code == 401


def test_notification_read_all_handles_empty_recipient():
    response = client.patch("/api/v1/notifications/read-all")
    assert response.status_code == 401


def test_push_token_registration_and_removal_are_user_scoped():
    uid = f"test-push-user-{uuid4()}"
    token = f"test-installation-{uuid4()}"
    db = SessionLocal()
    user = User(firebase_uid=uid, email=f"{uid}@example.test")
    db.add(user)
    db.commit()
    app.dependency_overrides[require_role] = lambda: (uid, UserRole.CITIZEN)
    try:
        registered = client.post(
            "/api/v1/notifications/device-token",
            json={"token": token, "platform": "android"},
        )
        assert registered.status_code == 200
        stored = db.query(PushDeviceToken).filter_by(token=token).one()
        assert stored.user_id == user.id

        removed = client.post(
            "/api/v1/notifications/device-token/unregister",
            json={"token": token},
        )
        assert removed.status_code == 200
        assert removed.json()["unregistered"] is True
    finally:
        app.dependency_overrides.pop(require_role, None)
        stored = db.query(PushDeviceToken).filter_by(token=token).one_or_none()
        if stored:
            db.delete(stored)
        db.delete(user)
        db.commit()
        db.close()


def test_notification_delivery_uses_registered_firebase_installation(
    monkeypatch,
):
    uid = f"test-push-recipient-{uuid4()}"
    token = f"test-installation-{uuid4()}"
    db = SessionLocal()
    user = User(firebase_uid=uid, email=f"{uid}@example.test")
    db.add(user)
    db.commit()
    db.add(
        PushDeviceToken(
            user_id=user.id,
            token=token,
            platform="android",
        )
    )
    db.commit()
    sent_messages = []
    monkeypatch.setattr(
        "app.main.firebase_admin_app",
        lambda: object(),
    )
    monkeypatch.setattr(
        "firebase_admin.messaging.send",
        lambda message, app=None: sent_messages.append(message) or "message-id",
    )
    app.dependency_overrides[require_administrator] = (
        lambda: ("admin-uid", UserRole.ADMINISTRATOR)
    )
    try:
        response = client.post(
            "/api/v1/notifications",
            params={
                "recipient_id": user.id,
                "title": "Rescue update",
                "body": "A rescue has changed.",
            },
        )
        assert response.status_code == 200
        assert response.json()["push_delivery"]["sent"] == 1
        assert response.json()["push_delivery"]["failed"] == 0
        assert token not in response.text
        assert len(sent_messages) == 1
    finally:
        app.dependency_overrides.pop(require_administrator, None)
        db.query(PushDeviceToken).filter_by(token=token).delete()
        db.delete(user)
        db.commit()
        db.close()


def test_role_headers_reject_citizen_acceptance():
    rescue = client.post(
        "/api/v1/rescues",
        json={"animal": "Bird", "emergency": "Injury"},
        headers={"Idempotency-Key": "test-citizen-role"},
    )
    response = client.post(
        f"/api/v1/rescues/{rescue.json()['id']}/accept",
        params={"organization_id": "org-test"},
        headers={"X-User-ID": "citizen-1", "X-User-Role": "citizen"},
    )
    assert response.status_code == 401


def test_client_role_claim_cannot_elevate_server_profile(monkeypatch):
    uid = f"test-citizen-{uuid4()}"
    db = SessionLocal()
    user = User(firebase_uid=uid, email=f"{uid}@example.test")
    db.add(user)
    db.commit()
    rescue = client.post(
        "/api/v1/rescues",
        json={"animal": "Dog", "emergency": "Injury"},
        headers={"Idempotency-Key": f"test-profile-role-{uuid4()}"},
    )
    monkeypatch.setattr(
        "app.main.verify_firebase_id_token",
        lambda _: {"uid": uid, "role": "administrator"},
    )
    try:
        response = client.post(
            f"/api/v1/rescues/{rescue.json()['id']}/accept",
            params={"organization_id": "org-test"},
            headers={
                "Authorization": "Bearer test-token",
                "X-User-ID": uid,
                "X-User-Role": "administrator",
            },
        )
        assert response.status_code == 403
    finally:
        db.delete(user)
        db.commit()
        db.close()


def test_duplicate_rescue_acceptance_is_conflict():
    unique_key = f"test-ngo-concurrency-{uuid4()}"
    rescue = client.post(
        "/api/v1/rescues",
        json={"animal": "Cat", "emergency": "Trapped"},
        headers={"Idempotency-Key": unique_key},
    )
    db = SessionLocal()
    org_one = Organization(
        name=f"Test NGO 1 {uuid4()}",
        organization_type="ngo",
        verification_status="approved",
        active=True,
    )
    org_two = Organization(
        name=f"Test NGO 2 {uuid4()}",
        organization_type="ngo",
        verification_status="approved",
        active=True,
    )
    db.add_all([org_one, org_two])
    db.commit()
    app.dependency_overrides[require_role] = lambda: ("ngo-1", UserRole.NGO)
    try:
        first = client.post(
            f"/api/v1/rescues/{rescue.json()['id']}/accept",
            params={"organization_id": org_one.id},
        )
        second = client.post(
            f"/api/v1/rescues/{rescue.json()['id']}/accept",
            params={"organization_id": org_two.id},
        )
        assert first.status_code == 200
        assert second.status_code == 409
    finally:
        app.dependency_overrides.pop(require_role, None)
        db.delete(org_one)
        db.delete(org_two)
        db.commit()
        db.close()


def test_payment_verification_never_marks_unverified_records_successful(
    monkeypatch,
):
    monkeypatch.setattr(settings, "razorpay_key_secret", "test-secret")
    db = SessionLocal()
    before = db.query(DonationRecord).count()
    response = client.post(
        "/api/v1/payments/verify",
        params={
            "order_id": "order-test",
            "payment_id": "payment-test",
            "signature": "invalid",
        },
    )
    assert response.status_code == 401
    assert db.query(DonationRecord).count() == before
    db.close()


def test_profile_and_support_routes_require_authenticated_profile():
    profile = client.get("/api/v1/users/me")
    assert profile.status_code == 401

    support = client.get("/api/v1/support-tickets")
    assert support.status_code == 401


def test_razorpay_webhook_requires_configured_secret(monkeypatch):
    monkeypatch.setattr(settings, "razorpay_webhook_secret", "")
    response = client.post(
        "/api/v1/payments/webhook",
        content=b"{}",
        headers={"x-razorpay-signature": "invalid"},
    )
    assert response.status_code == 503


def test_reverse_geocoding_returns_provider_address(monkeypatch):
    monkeypatch.setattr(
        settings,
        "geocoding_provider_url",
        "https://geo.example/search",
    )
    request_data = {}

    class MockAsyncClient:
        def __init__(self, timeout):
            assert timeout == 10

        async def __aenter__(self):
            return self

        async def __aexit__(self, *args):
            return False

        async def get(self, url, params, headers):
            request_data.update(url=url, params=params, headers=headers)
            return MockResponse()

    class MockResponse:
        def raise_for_status(self):
            return None

        def json(self):
            return {"display_name": "Verified address from provider"}

    monkeypatch.setattr(main_module.httpx, "AsyncClient", MockAsyncClient)
    response = client.get(
        "/api/v1/geocoding/reverse",
        params={"latitude": 12.5, "longitude": 77.5},
    )
    assert response.status_code == 200
    assert response.json()["address"] == "Verified address from provider"
    assert request_data["url"] == "https://geo.example/reverse"
    assert request_data["params"]["lat"] == 12.5
    assert request_data["params"]["lon"] == 77.5


def test_production_rejects_forged_role_headers():
    original = settings.app_env
    settings.app_env = "production"
    try:
        response = client.post(
            "/api/v1/rescues/test/accept",
            params={"organization_id": "org-test"},
            headers={"X-User-ID": "forged", "X-User-Role": "administrator"},
        )
        assert response.status_code == 401
    finally:
        settings.app_env = original
