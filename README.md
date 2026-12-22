# GamePulse v2 – Esports Data Warehouse (Group 09)

![GamePulse: match data flows from four games through Python and the SQL Server warehouse into Power BI](Screenshots/00_banner.jpg)

PandaScore API → Python (extract, clean) → SQL Server (staging → warehouse → reporting views → data marts) → Power BI.
Scope: Counter-Strike 2, Dota 2, League of Legends and Valorant, **matches from 2025-01-01 to today**,
plus a snapshot of upcoming and running matches.

Full report: `Documentation\GamePulse_Final_Report.pdf` (Word version in the same folder).

## Dashboards

| | |
|---|---|
| **1. Overview**<br>![Overview dashboard](Screenshots/01_overview.jpg) | **2. Competition**<br>![Competition dashboard](Screenshots/02_competition.jpg) |
| **3. Team performance**<br>![Team performance dashboard](Screenshots/03_team_performance.jpg) | **4. Time and region**<br>![Time and region dashboard](Screenshots/04_time_and_region.jpg) |
| **5. Upcoming**<br>![Upcoming dashboard](Screenshots/05_upcoming.jpg) | **6. Data quality**<br>![Data quality dashboard](Screenshots/06_data_quality.jpg) |
| **7. OLAP: competition**<br>![OLAP competition dashboard](Screenshots/07_olap_competition.jpg) | **8. OLAP: teams**<br>![OLAP teams dashboard](Screenshots/08_olap_teams.jpg) |

**Filter and drill-down**

| Filter: Valorant only | Drill-down: 2026 into quarters | Drill-down: tier S into leagues |
|---|---|---|
| ![Overview filtered to Valorant](Screenshots/09_filter_valorant.jpg) | ![2026 opened into quarters](Screenshots/10_drill_down_quarters.jpg) | ![Tier S opened into its leagues](Screenshots/11_drill_down_leagues.jpg) |

## Data model

Three fact tables share six dimensions (fact constellation).

![Data model with three fact tables and six dimensions](Screenshots/13_data_model.png)

The full pipeline, step by step: [architecture diagram](Screenshots/12_architecture.png)

## Tests

`12_test_suite.sql` runs 46 checks on the finished warehouse. All 46 pass.

![Test suite result in SSMS: 46 tests, 46 passed, 0 failed](Screenshots/14_test_results.png)

## Folder map

```
Game Pulse v2/
├─ .env                  your settings (copy from .env.example; never share or upload)
├─ .env.example          template for .env
├─ .gitignore            keeps .env, venv/ and Data/ out of git
├─ config.py             shared settings read by every script
├─ main.py               1. extract past matches (start date -> today)
├─ extract_upcoming.py   2. snapshot of upcoming + running matches
├─ requirements.txt
├─ Scripts/
│  ├─ transform.py       3. raw JSON -> clean relational CSVs + data-quality report
│  ├─ load_staging.py    4. CSVs -> SQL Server staging (stg schema)
│  └─ run_sql.py         5. runs SQL files and prints their results
├─ sql scripts/
│  ├─ 01_create_staging.sql       staging tables (stg)
│  ├─ 02_create_warehouse.sql     star schema: 6 dimensions, 3 facts, 19 foreign keys (dw)
│  ├─ 03_load_warehouse.sql       load dimensions + facts, business rules, whole-year calendar
│  ├─ 04_validate_warehouse.sql   post-load validation (every row should say OK)
│  ├─ 05_reporting_views.sql      reporting views for Power BI (rpt)
│  ├─ 06_analysis_queries.sql     15 analysis questions
│  ├─ 07_elite_team_ranking.sql   top S/A-tier teams per game
│  ├─ 08_overdue_upcoming.sql     overdue vs upcoming matches
│  ├─ 09_quality_checks.sql       data-quality profiling
│  ├─ 10_data_marts.sql           data marts mart_competition and mart_team
│  ├─ 11_olap_operations.sql      roll-up, drill-down, slice, dice, pivot, drill-across,
│  │                              drill-through, CUBE / GROUPING SETS, ranking
│  └─ 12_test_suite.sql           automated test suite (46 tests, PASS / FAIL table)
├─ Power BI/
│  ├─ GamePulse.pbix              the dashboards (8 pages)
│  ├─ GamePulse.pbip + GamePulse.Report/ + GamePulse.SemanticModel/   same report as a code project
│  ├─ GamePulse_measures.dax      all 71 DAX measures
│  ├─ GamePulse_theme.json        light theme
│  └─ README_PowerBI.md           pages, measures, model and OLAP mapping
├─ Documentation/
│  ├─ GamePulse_Final_Report.docx / .pdf    final project report
│  └─ GamePulse_Documentation.docx / .pdf   technical documentation
├─ Presentations/        the slide deck (PowerPoint)
├─ Screenshots/          dashboards, diagrams and test results shown in this README
├─ analysis_results.txt, result_07.txt, result_08.txt   saved output of scripts 06, 07, 08
└─ Data/
   ├─ Raw/past/<game>/page_0001.json ...   one file per API page
   ├─ Raw/upcoming/<game>.json, snapshot.json
   └─ Clean/*.csv, dq_report.txt
```

## Run order

```
pip install -r requirements.txt
python main.py                                  # ~10-15 min, resumable: just run again if it stops
python extract_upcoming.py
python Scripts\transform.py
python Scripts\load_staging.py
python Scripts\run_sql.py                       # runs 02, 03, 04, 05; validation rows should say OK
python Scripts\run_sql.py 10_data_marts.sql     # builds the data marts
python Scripts\run_sql.py 12_test_suite.sql     # every test should say PASS (46 / 46)
```

Then open `Power BI\GamePulse.pbix` and click **Refresh**. If the first refresh shows a
"cyclic reference" error, click Refresh again (a temporary Power BI error, not a model problem).

Optional scripts (run any time after the steps above, in SSMS or with run_sql.py):
06, 07, 08, 09 (analysis and quality) and 11 (OLAP operations).

To refresh the data later (for example before the demo): delete `Data\Raw\past` (or one game's
folder inside it), then run all the steps again. To refresh only the schedule, rerun
`extract_upcoming.py` and the steps after it.

## Design decisions (for the report)

| # | Decision | Reason |
|---|---|---|
| 1 | PandaScore is the only source | Liquipedia blocks automated access; OpenDota requires a paid plan. Variety comes from four games instead of three sources. |
| 2 | Window 2025-01-01 → today for every game | Equal time coverage for all games, two calendar years for year-over-year and monthly trends. |
| 3 | One raw file per API page, sorted newest-first | A crash cannot corrupt earlier data, and extraction resumes where it stopped. |
| 4 | Scores and winners only for finished matches | Canceled and unplayed matches carry 0–0 placeholders, which are not results. |
| 5 | Problem rows are flagged, not deleted (`dq_flag`) | Keeps the warehouse complete and auditable. Flags: missing/TBD opponent, winner not in match, possible duplicate, draw with winner, maps incomplete. 93.3% of matches have no flag. |
| 6 | Dim_Player dropped | The free plan gives no player data linked to matches. |
| 7 | Fact_MatchGame kept | Games are embedded in every match record. The match score equals the finished maps except in 20 matches where the source sent too few maps; those are flagged `maps_incomplete`. |
| 8 | Fact_TeamMatch added (one row per team per match) | team1 wins 53–56% of matches, so win rates must be computed per team, not per team1 slot. |
| 9 | Surrogate keys + source ids, "Unknown" (-1) members | Missing teams or dates never break foreign keys. |
| 10 | Calendar covers whole years (2025-01-01 to 2027-12-31) | Month keys (first day of the month) and year-to-date measures always find their date. |
| 11 | Durations kept only between 10 minutes and 24 hours | Shorter or longer values are timestamp errors and would distort the average. |
| 12 | Two dependent data marts built from dw | mart_competition (organisers) and mart_team (analysts) are pre-aggregated but share the warehouse dimensions, so their numbers always reconcile. |
| 13 | Upcoming matches are a snapshot | Label the dashboard "as of <snapshot date>"; a scheduled match whose date has passed is shown as Overdue. |

Schema: fact constellation – Fact_Match, Fact_MatchGame and Fact_TeamMatch share
Dim_Game, Dim_League, Dim_Series, Dim_Tournament, Dim_Team and Dim_Date.
Data marts: mart_competition.Fact_MatchSummary, mart_team.Fact_TeamMonthly, mart_team.Fact_HeadToHead.

Known caveats: CS2 has far more low-tier (D) matches than the other games, so filter by tier when
comparing volumes; about 8% of tournaments have no region ("Unknown"). The pipeline is run by hand
(no scheduler yet) and reloads everything on each run.
