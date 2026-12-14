"""Small inventory API used to demonstrate the platform end to end."""
import os
import socket
import time

from flask import Flask, jsonify, request
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest

app = Flask(__name__)

APP_VERSION = os.getenv("APP_VERSION", "dev")
APP_ENV = os.getenv("APP_ENV", "local")

REQUESTS = Counter("http_requests_total", "HTTP requests", ["method", "path", "status"])
LATENCY = Histogram("http_request_duration_seconds", "Request latency", ["path"])

ITEMS = {1: {"id": 1, "name": "laptop", "qty": 5}, 2: {"id": 2, "name": "monitor", "qty": 3}}


@app.before_request
def _start_timer():
    request._start = time.perf_counter()


@app.after_request
def _record(response):
    path = request.url_rule.rule if request.url_rule else "unknown"
    REQUESTS.labels(request.method, path, response.status_code).inc()
    LATENCY.labels(path).observe(time.perf_counter() - getattr(request, "_start", time.perf_counter()))
    return response


@app.get("/")
def index():
    return jsonify(service="inventory-api", version=APP_VERSION, env=APP_ENV, pod=socket.gethostname())


@app.get("/api/items")
def list_items():
    return jsonify(list(ITEMS.values()))


@app.post("/api/items")
def add_item():
    data = request.get_json(silent=True) or {}
    if not data.get("name"):
        return jsonify(error="name is required"), 400
    new_id = max(ITEMS) + 1 if ITEMS else 1
    ITEMS[new_id] = {"id": new_id, "name": data["name"], "qty": int(data.get("qty", 0))}
    return jsonify(ITEMS[new_id]), 201


@app.get("/healthz")
def healthz():
    return jsonify(status="ok")


@app.get("/readyz")
def readyz():
    return jsonify(status="ready")


@app.get("/metrics")
def metrics():
    return generate_latest(), 200, {"Content-Type": CONTENT_TYPE_LATEST}


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8080)
