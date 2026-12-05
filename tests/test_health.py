import os

from fastapi.testclient import TestClient

from next_departures_api.main import app

test_client = TestClient(app)


def test_health_with_sha(monkeypatch):
    monkeypatch.setenv("IMAGE_SHA", "12345678ah")
    response = test_client.get("/health")
    assert response.status_code == 200
    assert os.getenv("IMAGE_SHA") == "12345678ah"
    assert response.json() == {"status": "ok", "image_sha": "12345678ah"}


def test_health_no_sha():
    response = test_client.get("/health")
    assert os.getenv("IMAGE_SHA", None) == None
    assert response.json() == {"status": "ok", "image_sha": None}
