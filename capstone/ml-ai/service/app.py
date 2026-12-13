#!/usr/bin/env python3
"""ML & AI track inference service.

POST /predict with {"title": "..."} returns a suggested category and severity
with a confidence for each. It's only a suggestion, a person makes the call.
The models load once at startup.
"""
import os

import joblib
from flask import Flask, jsonify, request

HERE = os.path.dirname(os.path.abspath(__file__))
MODEL_DIR = os.environ.get("MODEL_DIR", os.path.join(HERE, "models"))
MODEL_VERSION = os.environ.get("MODEL_VERSION", "v1")
PORT = int(os.environ.get("PORT", "5001"))
MAX_TITLE = 300
TARGETS = ("category", "severity")

MODELS = {t: joblib.load(os.path.join(MODEL_DIR, f"{t}.joblib")) for t in TARGETS}

app = Flask(__name__)


def suggest(title):
    answer, confidence = {}, {}
    for target, model in MODELS.items():
        probs = model.predict_proba([title])[0]
        best = int(probs.argmax())
        answer[target] = str(model.classes_[best])
        confidence[target] = round(float(probs[best]), 3)
    answer["confidence"] = confidence
    return answer


@app.get("/health")
def health():
    return jsonify(status="ok", model_version=MODEL_VERSION)


@app.post("/predict")
def predict():
    body = request.get_json(silent=True) or {}
    title = body.get("title")
    if not isinstance(title, str) or not title.strip():
        return jsonify(error='send {"title": "..."} with a title'), 400
    answer = suggest(title.strip()[:MAX_TITLE])
    answer["advisory"] = True
    answer["model_version"] = MODEL_VERSION
    return jsonify(answer)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=PORT)
