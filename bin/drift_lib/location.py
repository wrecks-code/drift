"""Where this machine is, found from its internet address, when drift · Region & Location has no
place and "Find my location automatically" is on there (off: nothing here is asked). One source and one cache for everything that needs it:
drift-night-light (this module) and the bar's Weather service (kit/services/Weather.qml, which
fetches the same URL and reads and writes the same file; tests/unit/test_night_light.py holds the
two to it).

The cache is ~/.cache/drift/location.json, {"lat": 52.52, "lon": 13.4, "at": <unix seconds>}. It
counts as fresh for MAX_AGE; a reader that finds it stale or missing looks the place up again.
Standard library only."""
import json
import os
import time
import urllib.request
from pathlib import Path

from .helpers import USER_AGENT, write_atomic

URL = "https://ipinfo.io/json"
MAX_AGE = 6 * 3600
# After a failed lookup, the next try waits this long.
RETRY = 600


def cache_path():
    from .paths import DRIFT_CACHE
    return DRIFT_CACHE / "location.json"


def coords(lat, lon):
    """(lat, lon) as floats when both are numbers in range, else None."""
    try:
        lat, lon = float(lat), float(lon)
    except (TypeError, ValueError):
        return None
    if not (-90 <= lat <= 90 and -180 <= lon <= 180) or lat != lat or lon != lon:
        return None
    return lat, lon


def parse_answer(answer):
    """The lookup's JSON answer -> (lat, lon), or None (`loc` is "lat,lon"; a private address
    gets {"bogon": true} and no `loc`)."""
    loc = answer.get("loc") if isinstance(answer, dict) else None
    if not isinstance(loc, str) or loc.count(",") != 1:
        return None
    return coords(*loc.split(","))


def read_cache(path=None):
    """(lat, lon, at) from the cache, or None when it is missing or unreadable."""
    try:
        j = json.loads((path or cache_path()).read_text())
        c = coords(j["lat"], j["lon"])
        at = float(j["at"])
    except (OSError, ValueError, KeyError, TypeError):
        return None
    return (*c, at) if c else None


def write_cache(lat, lon, at=None, path=None):
    """Writes the cache by rename, so a reader never sees half a file."""
    path = path or cache_path()
    write_atomic(path, json.dumps({"lat": lat, "lon": lon, "at": int(at if at is not None else time.time())}) + "\n")


def lookup(timeout=5):
    """(lat, lon) for this machine's internet address, or None. Raises nothing."""
    try:
        req = urllib.request.Request(URL, headers={"Accept": "application/json", "User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return parse_answer(json.loads(r.read(65536)))
    except Exception:  # noqa: BLE001 - offline, DNS, TLS, a broken answer: all mean "not now"
        return None


def fresh(cached, now=None):
    return cached is not None and (now if now is not None else time.time()) - cached[2] < MAX_AGE
