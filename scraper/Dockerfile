# Laufzeitumgebung für risextractor. Der Code wird per docker-compose eingebunden
# (./scraper -> /app/scraper), Änderungen daran wirken also ohne Neubau des Images.
# Neu bauen nur, wenn sich requirements.txt ändert. Die COPY-Zeile macht das Image
# zusätzlich ohne Compose lauffähig.
FROM python:3.11-slim
ENV TZ=Europe/Berlin PYTHONIOENCODING=utf-8 PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt
# scraper_config.py liest "defaults.yml" und "../config/runtime.yml" relativ zum
# Arbeitsverzeichnis; Ergebnisse landen in ../output (= /app/output).
WORKDIR /app/scraper
COPY *.py defaults.yml ./
# Kein CMD: ohne Argumente = ganzer Bereich ranges.sessions; update.sh übergibt --recent.
ENTRYPOINT ["python", "/app/scraper/scraper.py"]
