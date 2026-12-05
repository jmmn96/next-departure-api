from fastapi.testclient import TestClient

from next_departures_api.main import app

test_client = TestClient(app)


def test_health_reports_image_sha(monkeypatch):
    monkeypatch.setenv("IMAGE_SHA", "12345678ah")

    response = test_client.get("/health")

    assert response.status_code == 200
    assert response.json() == {"status": "ok", "image_sha": "12345678ah"}


def test_health_without_image_sha_reports_none(monkeypatch):
    monkeypatch.delenv("IMAGE_SHA", raising=False)

    response = test_client.get("/health")

    assert response.status_code == 200
    assert response.json() == {"status": "ok", "image_sha": None}


def test_health_with_empty_image_sha_reports_none(monkeypatch):
    # The Dockerfile sets IMAGE_SHA="" when the image is built without the build arg.
    monkeypatch.setenv("IMAGE_SHA", "")

    response = test_client.get("/health")

    assert response.status_code == 200
    assert response.json() == {"status": "ok", "image_sha": None}
