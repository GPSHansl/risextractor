# risextractor – Image mit fest eingebautem Code.
# Nach Code-Änderungen neu bauen; update.sh erledigt das vor jedem Lauf
# ("docker compose build -q", dank Cache nur bei Änderungen wirklich).
FROM python:3.11-slim
ENV TZ=Europe/Berlin PYTHONIOENCODING=utf-8 PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt
# scraper_config.py liest "defaults.yml" und "../config/runtime.yml" relativ zum
# Arbeitsverzeichnis; Ergebnisse landen in ../output (= /app/output).
# config/ und output/ kommen per Volume (siehe docker-compose.yml).
WORKDIR /app/scraper
COPY *.py defaults.yml ./
# Kein CMD: ohne Argumente = ganzer Bereich ranges.sessions; update.sh übergibt --recent.
ENTRYPOINT ["python", "/app/scraper/scraper.py"]
