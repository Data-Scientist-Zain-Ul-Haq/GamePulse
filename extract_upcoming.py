# extract_upcoming.py
# Step 2: download the matches that are running now or scheduled for later.
# This is a snapshot of the schedule, so we also save the time we took it.
# Running it again replaces the old snapshot.

import json
from datetime import datetime, timezone

import requests

import config

if not config.PANDASCORE_TOKEN:
    raise SystemExit("PANDASCORE_TOKEN is missing in the .env file")

headers = {"Authorization": "Bearer " + config.PANDASCORE_TOKEN}
config.UPCOMING_DIR.mkdir(parents=True, exist_ok=True)


def get_all_pages(url):
    """Download every page of an endpoint (at most 10 pages)."""
    matches = []
    for page in range(1, 11):
        response = requests.get(url, headers=headers,
                                params={"page": page, "per_page": 100}, timeout=60)
        if response.status_code != 200:
            print("  error", response.status_code, "for", url)
            break
        data = response.json()
        matches.extend(data)
        if len(data) < 100:  # last page
            break
    return matches


for game, slug in config.GAMES.items():
    running = get_all_pages(f"{config.API_URL}/{slug}/matches/running")
    upcoming = get_all_pages(f"{config.API_URL}/{slug}/matches/upcoming")

    # a match can appear in both lists while it starts, so keep each id once
    unique = {}
    for match in running + upcoming:
        if match["id"] not in unique:
            unique[match["id"]] = match

    with open(config.UPCOMING_DIR / f"{game}.json", "w", encoding="utf-8") as file:
        json.dump(list(unique.values()), file)

    print(f"{game}: {len(running)} running, {len(upcoming)} upcoming")

snapshot_time = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S")
with open(config.UPCOMING_DIR / "snapshot.json", "w", encoding="utf-8") as file:
    json.dump({"extracted_at_utc": snapshot_time}, file)

print("Snapshot taken at", snapshot_time, "UTC")
