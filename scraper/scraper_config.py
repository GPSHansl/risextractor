"""Einstellungen aus Umgebungsvariablen (Docker: über docker-compose.yml aus .env).

Lokal ohne Docker wird zusätzlich <Projekt>/.env gelesen, falls vorhanden;
bereits gesetzte Umgebungsvariablen haben Vorrang. Doku: .env.example.
"""
import logging
import os
import sys

log = logging.getLogger("ris_scraper.config")

PROJECT_ENV = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".env")

# Feste Namen innerhalb des Ausgabeordners
DOCUMENTS_SUBDIR = "documents"
CHECKSUM_FILE = "checksums.json"


def _load_dotenv(path):
    """Minimaler .env-Leser (KEY=VALUE, # Kommentare), überschreibt nichts."""
    if not os.path.isfile(path):
        return
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, _, value = line.partition("=")
            key, value = key.strip(), value.strip()
            if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
                value = value[1:-1]
            os.environ.setdefault(key, value)


def _int(name, default):
    raw = os.environ.get(name, "").strip()
    if not raw:
        return default
    try:
        return int(raw)
    except ValueError:
        sys.exit(f"Konfigurationsfehler: {name} muss eine Zahl sein, ist aber '{raw}'")


def load_config():

    log.info("Loading configuration from environment")
    _load_dotenv(PROJECT_ENV)

    base_url = os.environ.get("RIS_BASE_URL", "").strip()
    if not base_url:
        sys.exit("Konfigurationsfehler: RIS_BASE_URL fehlt (siehe .env.example)")
    if not base_url.endswith("/"):
        base_url += "/"

    output_dir = os.environ.get("RIS_OUTPUT_DIR", "").strip() or "../output"
    pl_url = os.environ.get("PL_URL", "").strip()
    pl_token = os.environ.get("PL_TOKEN", "").strip()

    cfg = {
        "ris": {"base_url": base_url},
        "ranges": {"sessions": {
            "start": _int("RIS_SESSION_START", 1),
            "end": _int("RIS_SESSION_END", 1000),
        }},
        "scraper": {
            "request_timeout": _int("RIS_REQUEST_TIMEOUT", 30),
            "output_dir": DOCUMENTS_SUBDIR,
        },
        # Regelmäßige Läufe (--recent): Tage zurück erneut prüfen, IDs voraus suchen
        "recent": {
            "days": _int("RIS_RECENT_DAYS", 60),
            "ahead": _int("RIS_LOOKAHEAD", 100),
        },
        "storage_json": {"enabled": True, "output_dir": output_dir},
        "paperless": {
            # Upload nur, wenn URL und Token gesetzt sind
            "enabled": bool(pl_url and pl_token),
            "url": pl_url,
            "token": pl_token,
            "checksum_file": CHECKSUM_FILE,
        },
    }

    log.info(
        "Configuration loaded: base_url=%s sessions=%d-%d recent=%dd/+%d output=%s paperless=%s",
        base_url, cfg["ranges"]["sessions"]["start"], cfg["ranges"]["sessions"]["end"],
        cfg["recent"]["days"], cfg["recent"]["ahead"],
        output_dir, "on" if cfg["paperless"]["enabled"] else "off",
    )
    return cfg
