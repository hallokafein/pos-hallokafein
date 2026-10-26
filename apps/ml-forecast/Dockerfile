# syntax=docker/dockerfile:1
FROM python:3.12-slim

WORKDIR /app

COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt

COPY forecast_rf.py ./

# Bound to all interfaces so the API container can reach it over the Compose
# network. Only publish this port inside the private network, never publicly.
ENV ML_FORECAST_HOST=0.0.0.0
ENV ML_FORECAST_PORT=8001

EXPOSE 8001

USER nobody

CMD ["python", "forecast_rf.py", "serve"]
