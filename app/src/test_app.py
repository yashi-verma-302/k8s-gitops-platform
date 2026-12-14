from app import app


def client():
    app.config["TESTING"] = True
    return app.test_client()


def test_health():
    assert client().get("/healthz").status_code == 200


def test_list_items():
    resp = client().get("/api/items")
    assert resp.status_code == 200
    assert len(resp.get_json()) >= 2


def test_add_item_requires_name():
    assert client().post("/api/items", json={}).status_code == 400


def test_add_item():
    resp = client().post("/api/items", json={"name": "keyboard", "qty": 2})
    assert resp.status_code == 201
    assert resp.get_json()["name"] == "keyboard"


def test_metrics():
    resp = client().get("/metrics")
    assert b"http_requests_total" in resp.data
