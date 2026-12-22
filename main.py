# main.py
# Step 1: download the past matches of the four games from PandaScore,
# from START_DATE (in .env) up to today.
#
# The API gives 100 matches per page. We ask for the newest matches first
# and keep going back page by page until we pass START_DATE.
# Every page is saved as its own JSON file, so if the script stops
# (internet problem, rate limit) we can run it again and it continues.

import json
import time
from datetime import date, timedelta

import requests

import config

if not config.PANDASCORE_TOKEN:
    raise SystemExit("PANDASCORE_TOKEN is missing in the .env file")

headers = {"Authorization": "Bearer " + config.PANDASCORE_TOKEN}

# we download one extra week before START_DATE; transform.py removes it later
stop_date = str(date.fromisoformat(config.START_DATE) - timedelta(days=7))


def get_page(url, page):
    """Download one page of matches. Returns a list, or None if it failed."""
    params = {"page": page, "per_page": 100, "sort": "-scheduled_at"}

    for attempt in range(5):  # try up to 5 times
        try:
            response = requests.get(url, headers=headers, params=params, timeout=60)

            if response.status_code == 429:  # too many requests this hour
                print("Rate limit reached, waiting 60 seconds...")
                time.sleep(60)
                continue

            response.raise_for_status()  # stop on errors like 401 (wrong token)
            return response.json()

        except requests.exceptions.RequestException as error:
            print("Request failed:", error)
            time.sleep(5)

    return None


def download_game(game, slug):
    folder = config.PAST_DIR / game
    folder.mkdir(parents=True, exist_ok=True)

    if (folder / "done.txt").exists():
        print(game, "already downloaded, skipping")
        return

    # continue after the pages that are already saved
    page = len(list(folder.glob("page_*.json"))) + 1
    url = f"{config.API_URL}/{slug}/matches/past"

    while True:
        matches = get_page(url, page)

        if matches is None:
            print("Could not download page", page, "- run main.py again later")
            return
        if len(matches) == 0:  # no more matches in the API
            break

        with open(folder / f"page_{page:04d}.json", "w", encoding="utf-8") as file:
            json.dump(matches, file)

        dates = [m["scheduled_at"] for m in matches if m["scheduled_at"]]
        oldest = min(dates)[:10]
        print(f"{game} page {page}: {len(matches)} matches, oldest {oldest}")

        # stop when we have gone past the start date or reached the last page
        if oldest < stop_date or len(matches) < 100:
            break

        page += 1
        time.sleep(config.WAIT_BETWEEN_REQUESTS)

    (folder / "done.txt").write_text("finished")


# download every game
for game, slug in config.GAMES.items():
    print("\n=====", game.upper(), "=====")
    download_game(game, slug)

# summary: how many unique matches we have per game
print("\n===== SUMMARY =====")
for game in config.GAMES:
    match_ids = set()
    for page_file in (config.PAST_DIR / game).glob("page_*.json"):
        with open(page_file, encoding="utf-8") as file:
            for match in json.load(file):
                match_ids.add(match["id"])
    print(f"{game}: {len(match_ids)} matches")
