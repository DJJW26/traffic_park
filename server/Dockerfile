FROM python:3.12-slim
ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1
WORKDIR /app
COPY requirements.txt /app/
RUN python -m pip install --no-cache-dir -r requirements.txt
COPY --chown=10001:10001 *.py /app/server/
COPY --chown=10001:10001 migrations /app/server/migrations/
USER 10001
CMD ["sh", "-c", "python -m server.migrate && exec uvicorn server.main:app --host 0.0.0.0 --port 8080 --no-access-log"]
