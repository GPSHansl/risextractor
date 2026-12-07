# risextractor – Image mit fest eingebautem Code.
# Nach Code-Änderungen neu bauen; update.sh erledigt das vor jedem Lauf
# ("docker compose build -q", dank Cache nur bei Änderungen wirklich).
# Einstellungen kommen als Umgebungsvariablen (docker-compose.yml / .env),
# Ergebnisse landen in /data (per Volume eingebunden).
FROM python:3.11-slim
ENV TZ=Europe/Berlin PYTHONIOENCODING=utf-8 PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 \
    RIS_OUTPUT_DIR=/data
COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt
WORKDIR /app
COPY *.py ./
VOLUME /data
# Kein CMD: ohne Argumente = ganzer Bereich RIS_SESSION_START..END; update.sh übergibt --recent.
ENTRYPOINT ["python", "/app/scraper.py"]
