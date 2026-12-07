FROM python:3.11-slim

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Alle Module + Defaults. scraper_config.py liest "defaults.yml" relativ zum
# Arbeitsverzeichnis (/app) und "../config/runtime.yml" (= /config/runtime.yml, per Volume).
COPY *.py defaults.yml ./

CMD ["python", "scraper.py"]
