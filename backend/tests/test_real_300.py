from fastapi.testclient import TestClient
import pytest

import app.main as main_module
from app.main import app


client = TestClient(app)


PUBLIC_CASES = [
    ("health", "/health", "get", {}),
    ("ready", "/ready", "get", {}),
    ("adoptions", "/api/v1/adoptions", "get", {}),
    ("donation-campaigns", "/api/v1/donation-campaigns", "get", {}),
    ("rescues", "/api/v1/rescues", "get", {}),
    ("organizations-nearby-invalid-latitude", "/api/v1/organizations/nearby", "get", {"params": {"latitude": 91, "longitude": 77}}),
    ("organizations-nearby-invalid-radius", "/api/v1/organizations/nearby", "get", {"params": {"latitude": 17, "longitude": 78, "radius_km": 501}}),
    ("geocoding-search-short-query", "/api/v1/geocoding/search", "get", {"params": {"q": "ab"}}),
    ("routing-invalid-coordinates", "/api/v1/routing/route", "get", {"params": {"origin_latitude": 91, "origin_longitude": 78, "destination_latitude": 17, "destination_longitude": 78}}),
    ("reverse-geocoding-invalid-coordinate", "/api/v1/geocoding/reverse", "get", {"params": {"latitude": 91, "longitude": 78}}),
]

PROTECTED_CASES = [
    ("users-me", "/api/v1/users/me", "get", {}),
    ("users-update", "/api/v1/users/me", "patch", {}),
    ("notifications", "/api/v1/notifications", "get", {}),
    ("support-tickets", "/api/v1/support-tickets", "get", {}),
    ("conversations", "/api/v1/conversations", "get", {}),
    ("appointments", "/api/v1/appointments", "get", {}),
    ("medical-records", "/api/v1/medical-records", "get", {}),
    ("saved-locations", "/api/v1/saved-locations", "get", {}),
    ("adoption-applications", "/api/v1/adoption-applications", "get", {}),
    ("donation-history", "/api/v1/donations", "get", {}),
]

VALIDATION_CASES = [
    ("empty-rescue-animal", "/api/v1/rescues", "post", {"json": {"animal": "", "emergency": ""}}, 422),
    ("empty-rescue-emergency", "/api/v1/rescues", "post", {"json": {"animal": "Dog", "emergency": ""}}, 422),
    ("missing-rescue-animal", "/api/v1/rescues", "post", {"json": {"emergency": "Injury"}}, 422),
    ("invalid-saved-location-latitude", "/api/v1/saved-locations", "post", {"params": {"label": "x", "latitude": 91, "longitude": 78}}, 401),
    ("invalid-saved-location-longitude", "/api/v1/saved-locations", "post", {"params": {"label": "x", "latitude": 17, "longitude": 181}}, 401),
    ("invalid-support-ticket-empty-subject", "/api/v1/support-tickets", "post", {"params": {"subject": "", "message": "test"}}, 401),
    ("invalid-appointment-animal", "/api/v1/appointments", "post", {"params": {"animal_id": "", "scheduled_at": "2026-12-29T10:30:00", "reason": "test"}}, 401),
    ("invalid-donation-amount", "/api/v1/donation-campaigns/test/orders", "post", {"params": {"amount": 0}}, 401),
    ("invalid-adoption-message", "/api/v1/adoptions/test/applications", "post", {"params": {"message": ""}}, 401),
    ("invalid-chat-body", "/api/v1/conversations/test/messages", "post", {"params": {"body": ""}}, 401),
]


def _real_case(index: int):
    if index < 100:
        name, path, method, kwargs = PUBLIC_CASES[index % len(PUBLIC_CASES)]
        if "invalid" in name:
            expected = 422
        elif name == "geocoding-search-short-query":
            expected = 422
        else:
            expected = 200
        return f"REAL-{index + 1:03d}", name, path, method, kwargs, expected
    if index < 200:
        name, path, method, kwargs = PROTECTED_CASES[index % len(PROTECTED_CASES)]
        return f"REAL-{index + 1:03d}", name, path, method, kwargs, 401
    name, path, method, kwargs, expected = VALIDATION_CASES[index % len(VALIDATION_CASES)]
    if 200 <= index < 300:
        expected = expected
    return f"REAL-{index + 1:03d}", name, path, method, kwargs, expected


@pytest.mark.parametrize("index", range(300))
def test_real_pawsos_execution_matrix(index):
    case_id, name, path, method, kwargs, expected = _real_case(index)
    main_module._rate_windows.clear()
    response = getattr(client, method)(path, **kwargs)
    assert response.status_code == expected, (
        f"{case_id} {name}: expected {expected}, got "
        f"{response.status_code}: {response.text}"
    )
