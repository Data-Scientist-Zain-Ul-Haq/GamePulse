# transform.py
# Step 3: turn the raw JSON from the API into clean tables (CSV files).
#
# Input : Data/Raw/past/<game>/page_*.json  and  Data/Raw/upcoming/<game>.json
# Output: Data/Clean/  dim_game, dim_league, dim_series, dim_tournament, dim_team,
#                      dim_date, fact_match, fact_match_game  (+ dq_report.txt)
#
# Cleaning rules:
#   - keep each match only once, and only matches on/after START_DATE
#   - a canceled or unplayed match has no score (the API sends 0-0, which is not a result)
#   - problems are not deleted, they are written in the dq_flag column

import json
import sys
from pathlib import Path

import pandas as pd

sys.path.append(str(Path(__file__).parent.parent))  # so we can import config.py
import config

config.CLEAN_DIR.mkdir(parents=True, exist_ok=True)


def to_utc(text):
    """'2026-03-01T15:00:00Z' -> '2026-03-01 15:00:00'  (None stays None)"""
    if not text:
        return None
    return pd.Timestamp(text).tz_convert("UTC").strftime("%Y-%m-%d %H:%M:%S")


def strip(text):
    """Remove extra spaces from names."""
    return text.strip() if isinstance(text, str) else text


def match_date(match):
    """The day a match was played (or is scheduled, if it has not begun)."""
    return (match.get("begin_at") or match.get("scheduled_at") or "")[:10]


# ------------------------------------------------------------
# 1. LOAD THE RAW MATCHES
# ------------------------------------------------------------
matches = []
seen_ids = set()
load_report = []

for game in config.GAMES:
    page_files = sorted((config.PAST_DIR / game).glob("page_*.json"))
    if not page_files:
        raise SystemExit(f"No data for {game}. Run main.py first.")

    raw = duplicates = too_old = no_date = 0
    for page_file in page_files:
        with open(page_file, encoding="utf-8") as file:
            for match in json.load(file):
                raw += 1
                if match["id"] in seen_ids:      # same match on two pages
                    duplicates += 1
                elif match_date(match) == "":
                    no_date += 1
                elif match_date(match) < config.START_DATE:   # the extra buffer week
                    too_old += 1
                else:
                    seen_ids.add(match["id"])
                    matches.append(match)
    kept = raw - duplicates - too_old - no_date
    load_report.append(f"  {game:<9} {raw:>6} | {duplicates:>5} | {too_old:>5} | {no_date:>3} | {kept:>6}"
                       f"   ({len(page_files)} pages)")

# upcoming and running matches (optional, from extract_upcoming.py)
upcoming_count = 0
for game in config.GAMES:
    upcoming_file = config.UPCOMING_DIR / f"{game}.json"
    if upcoming_file.exists():
        with open(upcoming_file, encoding="utf-8") as file:
            for match in json.load(file):
                if match["id"] not in seen_ids and match_date(match) != "":
                    seen_ids.add(match["id"])
                    matches.append(match)
                    upcoming_count += 1

snapshot_time = None
snapshot_file = config.UPCOMING_DIR / "snapshot.json"
if snapshot_file.exists():
    snapshot_time = json.loads(snapshot_file.read_text(encoding="utf-8"))["extracted_at_utc"]

# ------------------------------------------------------------
# 2. DIMENSION TABLES (one row per game, league, series, tournament, team)
# ------------------------------------------------------------
games, leagues, series, tournaments, teams = {}, {}, {}, {}, {}
games_of_team = {}

for m in matches:
    g = m["videogame"]
    games[g["id"]] = {"game_id": g["id"], "game_name": g["name"], "game_slug": g["slug"]}

    lg = m.get("league") or {}
    if lg.get("id") is not None:
        leagues[lg["id"]] = {"league_id": lg["id"], "league_name": strip(lg.get("name")),
                             "league_slug": lg.get("slug"), "league_url": lg.get("url")}

    s = m.get("serie") or {}
    if s.get("id") is not None:
        series[s["id"]] = {"series_id": s["id"], "league_id": s.get("league_id"),
                           "series_name": strip(s.get("name")),
                           "series_full_name": strip(s.get("full_name")),
                           "series_year": s.get("year"), "series_season": s.get("season"),
                           "series_begin_at": to_utc(s.get("begin_at")),
                           "series_end_at": to_utc(s.get("end_at"))}

    t = m.get("tournament") or {}
    if t.get("id") is not None:
        tournaments[t["id"]] = {"tournament_id": t["id"], "series_id": t.get("serie_id"),
                                "league_id": t.get("league_id"),
                                "tournament_name": strip(t.get("name")),
                                "tournament_type": t.get("type"),
                                "country": t.get("country"), "region": t.get("region"),
                                "tier": t.get("tier"), "prizepool": t.get("prizepool"),
                                "has_bracket": t.get("has_bracket"),
                                "tournament_begin_at": to_utc(t.get("begin_at")),
                                "tournament_end_at": to_utc(t.get("end_at"))}

    for opponent in m.get("opponents") or []:
        team = opponent.get("opponent") or {}
        if team.get("id") is None:
            continue
        teams[team["id"]] = {"team_id": team["id"], "team_name": strip(team.get("name")),
                             "acronym": strip(team.get("acronym")), "team_slug": team.get("slug"),
                             "location": team.get("location")}
        games_of_team.setdefault(team["id"], set()).add(g["id"])

# each team belongs to one game; appears_in_games lets us check that
for team_id, team in teams.items():
    team["game_id"] = min(games_of_team[team_id])
    team["appears_in_games"] = len(games_of_team[team_id])

# ------------------------------------------------------------
# 3. FACT TABLES
#    fact_match      : one row per match
#    fact_match_game : one row per game (map) inside a match
# ------------------------------------------------------------
fact_match = []
fact_match_game = []
seen_game_ids = set()

for m in matches:
    flags = []
    status = m.get("status")
    finished = status == "finished"

    team_ids = [o["opponent"]["id"] for o in (m.get("opponents") or []) if o.get("opponent")]
    team1 = team_ids[0] if len(team_ids) > 0 else None
    team2 = team_ids[1] if len(team_ids) > 1 else None
    if team1 is None or team2 is None:
        # a future match can have a team "to be decided"; a past one should not
        if status in ("not_started", "running"):
            flags.append("tbd_opponent")
        else:
            flags.append("missing_opponent")

    scores = {r["team_id"]: r["score"] for r in (m.get("results") or [])}
    score1 = scores.get(team1)
    score2 = scores.get(team2)
    winner = m.get("winner_id")
    had_winner = winner is not None
    is_draw = bool(m.get("draw")) or (finished and winner is None and not m.get("forfeit"))

    if not finished:
        # canceled / not played yet: the 0-0 from the API is not a real score
        if status == "canceled" and (score1 is not None or score2 is not None):
            flags.append("scores_ignored_not_completed")
        score1 = score2 = None
    else:
        if score1 is None or score2 is None:
            flags.append("missing_score")
        elif winner in (team1, team2):
            winner_lost = (winner == team1 and score1 < score2) or (winner == team2 and score2 < score1)
            if winner_lost or (score1 == score2 == 0 and not m.get("forfeit")):
                flags.append("winner_score_mismatch")
                score1 = score2 = None
        if winner is not None and winner not in (team1, team2):
            flags.append("winner_not_in_teams")
            winner = None
        if not had_winner and not is_draw:
            flags.append("finished_no_winner")

    played_at = to_utc(m.get("begin_at") or m.get("scheduled_at"))

    fact_match.append({
        "match_id": m["id"], "game_id": m["videogame"]["id"],
        "league_id": m.get("league_id"), "series_id": m.get("serie_id"),
        "tournament_id": m.get("tournament_id"),
        "date_key": int(played_at[:10].replace("-", "")),   # 2026-03-01 -> 20260301
        "match_name": strip(m.get("name")), "status": status, "match_type": m.get("match_type"),
        "number_of_games": m.get("number_of_games"),
        "scheduled_at": to_utc(m.get("scheduled_at")), "begin_at": to_utc(m.get("begin_at")),
        "end_at": to_utc(m.get("end_at")),
        "team1_id": team1, "team2_id": team2, "team1_score": score1, "team2_score": score2,
        "winner_team_id": winner if finished else None,
        "is_completed": int(finished), "is_draw": int(is_draw and finished),
        "is_forfeit": int(bool(m.get("forfeit"))), "is_rescheduled": int(bool(m.get("rescheduled"))),
        "dq_flag": ";".join(flags) if flags else None,
    })

    for game in m.get("games") or []:
        if game["id"] in seen_game_ids:
            continue
        seen_game_ids.add(game["id"])

        game_winner = (game.get("winner") or {}).get("id")
        game_flag = None
        if game_winner is not None and game_winner not in (team1, team2):
            game_flag = "winner_not_in_match_teams"
            game_winner = None

        fact_match_game.append({
            "game_match_id": game["id"], "match_id": m["id"], "game_id": m["videogame"]["id"],
            "position": game.get("position"), "status": game.get("status"),
            "length_seconds": game.get("length"), "begin_at": to_utc(game.get("begin_at")),
            "end_at": to_utc(game.get("end_at")), "winner_team_id": game_winner,
            "is_finished": int(bool(game.get("finished"))), "is_forfeit": int(bool(game.get("forfeit"))),
            "dq_flag": game_flag,
        })

# possible duplicates: same two teams, same time, same tournament, but different match ids
same_match = {}
for row in fact_match:
    if row["team1_id"] and row["team2_id"] and row["scheduled_at"]:
        pair = tuple(sorted([row["team1_id"], row["team2_id"]]))
        key = (pair, row["scheduled_at"], row["tournament_id"])
        same_match.setdefault(key, []).append(row)

for rows in same_match.values():
    if len(rows) > 1:
        for row in rows:
            row["dq_flag"] = (row["dq_flag"] + ";" if row["dq_flag"] else "") + "possible_duplicate"

# ------------------------------------------------------------
# 4. DATE DIMENSION: one row for every day from the first to the last match
# ------------------------------------------------------------
fm = pd.DataFrame(fact_match)
first_day = pd.to_datetime(str(fm["date_key"].min()), format="%Y%m%d")
last_day = pd.to_datetime(str(fm["date_key"].max()), format="%Y%m%d")
days = pd.date_range(first_day, last_day, freq="D")

dim_date = pd.DataFrame({
    "date_key": days.strftime("%Y%m%d").astype(int),
    "full_date": days.strftime("%Y-%m-%d"),
    "year": days.year, "quarter": days.quarter, "month": days.month,
    "month_name": days.strftime("%B"), "day": days.day,
    "weekday_name": days.strftime("%A"),
    "is_weekend": (days.day_of_week >= 5).astype(int),
})

# ------------------------------------------------------------
# 5. SAVE THE CSV FILES
# ------------------------------------------------------------
tables = {
    "dim_game": pd.DataFrame(games.values()),
    "dim_league": pd.DataFrame(leagues.values()),
    "dim_series": pd.DataFrame(series.values()),
    "dim_tournament": pd.DataFrame(tournaments.values()),
    "dim_team": pd.DataFrame(teams.values()),
    "dim_date": dim_date,
    "fact_match": fm,
    "fact_match_game": pd.DataFrame(fact_match_game),
}

for name, table in tables.items():
    # columns with empty values become decimals (5.0); turn whole numbers back into integers
    for column in table.columns:
        if table[column].dtype == "float64" and (table[column].dropna() % 1 == 0).all():
            table[column] = table[column].astype("Int64")
    table.to_csv(config.CLEAN_DIR / f"{name}.csv", index=False, encoding="utf-8-sig")

# ------------------------------------------------------------
# 6. DATA QUALITY REPORT (printed and saved to dq_report.txt)
# ------------------------------------------------------------
lines = ["GAMEPULSE - TRANSFORM & DATA QUALITY REPORT", "=" * 60,
         f"Window: {config.START_DATE} -> today",
         "Raw pages read per game (raw rows | duplicates | before window | no date | kept)"]
lines += load_report
lines.append("")
for name, table in tables.items():
    lines.append(f"{name:<18} {len(table):>7} rows")

lines += ["", "Per game (matches | completed | canceled | upcoming/running | draws | date range)"]
fm["game"] = fm["game_id"].map({g["game_id"]: g["game_name"] for g in games.values()})
for game_name, rows in fm.groupby("game"):
    first, last = str(rows["date_key"].min()), str(rows["date_key"].max())
    lines.append(f"  {game_name:<22} {len(rows):>5} | {rows['is_completed'].sum():>5} | "
                 f"{(rows['status'] == 'canceled').sum():>4} | "
                 f"{rows['status'].isin(['not_started', 'running']).sum():>4} | {rows['is_draw'].sum():>3} | "
                 f"{first[:4]}-{first[4:6]}-{first[6:]} -> {last[:4]}-{last[4:6]}-{last[6:]}")

lines.append("")
lines.append(f"Upcoming/running matches loaded: {upcoming_count}"
             + (f"  (schedule snapshot taken {snapshot_time} UTC)" if snapshot_time else ""))

lines += ["", "Data-quality flags (rows affected)"]
flag_counts = fm["dq_flag"].dropna().str.split(";").explode().value_counts()
for flag, count in flag_counts.items():
    lines.append(f"  {flag:<32} {count}")
if flag_counts.empty:
    lines.append("  none")

game_table = tables["fact_match_game"]
lines += ["",
          f"Game rows flagged winner_not_in_match_teams: {game_table['dq_flag'].notna().sum()}",
          f"Teams appearing in more than one game: {sum(t['appears_in_games'] > 1 for t in teams.values())}",
          f"Matches with NULL date_key: {fm['date_key'].isna().sum()}",
          f"Duplicate match_id: {fm['match_id'].duplicated().sum()}",
          f"Duplicate game rows: {game_table['game_match_id'].duplicated().sum()}"]

print("\n".join(lines))
(config.CLEAN_DIR / "dq_report.txt").write_text("\n".join(lines), encoding="utf-8")
