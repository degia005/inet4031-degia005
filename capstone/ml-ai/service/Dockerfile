# Image for the ML & AI inference service. Build it from capstone/ml-ai:
#   docker build -t ml-ai-infer:v1 -f service/Dockerfile .
# Same Python version and packages that trained the models.
FROM python:3.14-slim

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
WORKDIR /app

COPY service/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY --chmod=644 service/app.py ./app.py
COPY --chmod=644 models/category.joblib models/severity.joblib ./models/
# The service runs as a non-root user, so it has to be able to open the models folder.
RUN chmod 755 /app/models

USER 10001:10001
EXPOSE 5001
CMD ["python", "app.py"]
