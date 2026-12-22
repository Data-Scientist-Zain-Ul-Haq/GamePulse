USE GamePulse;
GO

/* ---------- OP1. ROLL-UP: matches by game, year and quarter, with subtotals ----------
   ROLLUP adds a subtotal for every level: game+year, game, and the grand total.
   Rows where a column shows 'ALL' are the rolled-up (aggregated) levels. */
SELECT CASE WHEN GROUPING(g.game_short)       = 1 THEN 'ALL GAMES'    ELSE g.game_short END AS game,
       CASE WHEN GROUPING(d.calendar_year)    = 1 THEN 'ALL YEARS'    ELSE CAST(d.calendar_year AS VARCHAR(4)) END AS [year],
       CASE WHEN GROUPING(d.calendar_quarter) = 1 THEN 'ALL QUARTERS' ELSE CONCAT('Q', d.calendar_quarter) END AS [quarter],
       SUM(f.completed_matches) AS completed_matches
FROM mart_competition.Fact_MatchSummary f
JOIN mart_competition.Dim_Game g ON g.game_key = f.game_key
JOIN mart_competition.Dim_Date d ON d.date_key = f.date_key
WHERE f.completed_matches > 0
GROUP BY ROLLUP (g.game_short, d.calendar_year, d.calendar_quarter)
ORDER BY GROUPING(g.game_short), g.game_short, GROUPING(d.calendar_year), d.calendar_year,
         GROUPING(d.calendar_quarter), d.calendar_quarter;
GO

/* ---------- OP2. DRILL-DOWN: Valorant, from year to quarter to month ----------
   Same measure, three levels of the Date hierarchy, one result per level. */
-- level 1: year
SELECT d.calendar_year AS [year], SUM(f.completed_matches) AS completed_matches
FROM mart_competition.Fact_MatchSummary f
JOIN mart_competition.Dim_Date d ON d.date_key = f.date_key
JOIN mart_competition.Dim_Game g ON g.game_key = f.game_key
WHERE g.game_short = N'Valorant'
GROUP BY d.calendar_year
ORDER BY [year];
GO
-- level 2: drill into 2026 -> quarters
SELECT d.calendar_year AS [year], CONCAT('Q', d.calendar_quarter) AS [quarter], SUM(f.completed_matches) AS completed_matches
FROM mart_competition.Fact_MatchSummary f
JOIN mart_competition.Dim_Date d ON d.date_key = f.date_key
JOIN mart_competition.Dim_Game g ON g.game_key = f.game_key
WHERE g.game_short = N'Valorant' AND d.calendar_year = 2026
GROUP BY d.calendar_year, d.calendar_quarter
ORDER BY d.calendar_quarter;
GO
-- level 3: drill into 2026 Q2 -> months
SELECT d.calendar_year AS [year], CONCAT('Q', d.calendar_quarter) AS [quarter], d.month_name AS [month],
       SUM(f.completed_matches) AS completed_matches
FROM mart_competition.Fact_MatchSummary f
JOIN mart_competition.Dim_Date d ON d.date_key = f.date_key
JOIN mart_competition.Dim_Game g ON g.game_key = f.game_key
WHERE g.game_short = N'Valorant' AND d.calendar_year = 2026 AND d.calendar_quarter = 2
GROUP BY d.calendar_year, d.calendar_quarter, d.calendar_month, d.month_name
ORDER BY d.calendar_month;
GO

/* ---------- OP3. SLICE: year = 2026 (one dimension fixed), seen by game and tier ---------- */
SELECT g.game_short AS game, ISNULL(UPPER(t.tier), 'Unknown') AS tier,
       SUM(f.total_matches)     AS total_matches,
       SUM(f.completed_matches) AS completed_matches,
       SUM(f.canceled_matches)  AS canceled_matches
FROM mart_competition.Fact_MatchSummary f
JOIN mart_competition.Dim_Date       d ON d.date_key = f.date_key
JOIN mart_competition.Dim_Game       g ON g.game_key = f.game_key
JOIN mart_competition.Dim_Tournament t ON t.tournament_key = f.tournament_key
WHERE d.calendar_year = 2026                                  -- the slice
GROUP BY g.game_short, t.tier
ORDER BY g.game_short, t.tier;
GO

/* ---------- OP4. DICE: sub-cube = (CS2, Valorant) x (tier S, A) x (WEU, EEU) x (2025, 2026) ---------- */
SELECT g.game_short AS game, UPPER(t.tier) AS tier, t.region, d.calendar_year AS [year],
       SUM(f.completed_matches) AS completed_matches,
       CAST(100.0 * SUM(f.canceled_matches) / NULLIF(SUM(f.completed_matches) + SUM(f.canceled_matches), 0)
            AS DECIMAL(5, 1)) AS cancel_rate_pct
FROM mart_competition.Fact_MatchSummary f
JOIN mart_competition.Dim_Date       d ON d.date_key = f.date_key
JOIN mart_competition.Dim_Game       g ON g.game_key = f.game_key
JOIN mart_competition.Dim_Tournament t ON t.tournament_key = f.tournament_key
WHERE g.game_short IN (N'CS2', N'Valorant')                   -- the dice
  AND UPPER(t.tier) IN (N'S', N'A')
  AND t.region IN (N'WEU', N'EEU')
  AND d.calendar_year IN (2025, 2026)
GROUP BY g.game_short, t.tier, t.region, d.calendar_year
ORDER BY game, tier, t.region, [year];
GO

/* ---------- OP5. PIVOT (rotate): quarters as rows, games as columns ---------- */
SELECT year_quarter, [CS2], [Dota 2], [LoL], [Valorant],
       [CS2] + [Dota 2] + [LoL] + [Valorant] AS all_games
FROM (
    SELECT CONCAT(d.calendar_year, '-Q', d.calendar_quarter) AS year_quarter,
           g.game_short, f.completed_matches
    FROM mart_competition.Fact_MatchSummary f
    JOIN mart_competition.Dim_Date d ON d.date_key = f.date_key
    JOIN mart_competition.Dim_Game g ON g.game_key = f.game_key
) src
PIVOT (SUM(completed_matches) FOR game_short IN ([CS2], [Dota 2], [LoL], [Valorant])) p
WHERE [CS2] + [Dota 2] + [LoL] + [Valorant] > 0
ORDER BY year_quarter;
GO

/* ---------- OP6. DRILL-ACROSS: competition mart + team mart on the conformed Game and Date ----------
   Each mart is aggregated to the SAME grain (game x year) first, then joined. */
WITH comp AS (
    SELECT f.game_key, d.calendar_year,
           SUM(f.completed_matches) AS completed_matches,
           COUNT(DISTINCT f.tournament_key) AS tournaments
    FROM mart_competition.Fact_MatchSummary f
    JOIN mart_competition.Dim_Date d ON d.date_key = f.date_key
    GROUP BY f.game_key, d.calendar_year
), team AS (
    SELECT tm.game_key, m.calendar_year,
           COUNT(DISTINCT tm.team_key) AS active_teams,
           SUM(tm.matches) AS team_match_rows
    FROM mart_team.Fact_TeamMonthly tm
    JOIN mart_team.Dim_Month m ON m.month_key = tm.month_key
    GROUP BY tm.game_key, m.calendar_year
)
SELECT g.game_short AS game, c.calendar_year AS [year],
       c.completed_matches, c.tournaments, t.active_teams,
       CAST(1.0 * c.completed_matches / NULLIF(t.active_teams, 0) AS DECIMAL(6, 1)) AS matches_per_team,
       CAST(1.0 * t.team_match_rows / NULLIF(c.completed_matches, 0) AS DECIMAL(4, 2)) AS team_rows_per_match
FROM comp c
JOIN team t ON t.game_key = c.game_key AND t.calendar_year = c.calendar_year
JOIN mart_competition.Dim_Game g ON g.game_key = c.game_key
ORDER BY game, [year];
GO

/* ---------- OP7. DRILL-THROUGH: from one aggregated cell to its detail rows ----------
   Cell: Valorant, tier S, March 2026 (from the mart) -> the individual matches (from dw). */
SELECT SUM(f.completed_matches) AS completed_matches_in_cell
FROM mart_competition.Fact_MatchSummary f
JOIN mart_competition.Dim_Date d ON d.date_key = f.date_key
JOIN mart_competition.Dim_Game g ON g.game_key = f.game_key
JOIN mart_competition.Dim_Tournament t ON t.tournament_key = f.tournament_key
WHERE g.game_short = N'Valorant' AND UPPER(t.tier) = N'S' AND d.calendar_year = 2026 AND d.calendar_month = 3;
GO
SELECT fm.match_id, d.full_date, t.tournament_name, fm.team1_name, fm.score_text, fm.team2_name, fm.winner_name
FROM rpt.Fact_Match fm
JOIN rpt.Dim_Date d       ON d.date_key = fm.date_key
JOIN rpt.Dim_Game g       ON g.game_key = fm.game_key
JOIN rpt.Dim_Tournament t ON t.tournament_key = fm.tournament_key
WHERE g.game_short = N'Valorant' AND t.tier = N'S' AND d.calendar_year = 2026 AND d.calendar_month = 3
  AND fm.is_completed = 1
ORDER BY d.full_date;
GO

/* ---------- OP8. CUBE and GROUPING SETS: every aggregation level in one query ---------- */
-- CUBE(game, tier): game x tier, each game, each tier, grand total
SELECT CASE WHEN GROUPING(g.game_short) = 1 THEN 'ALL' ELSE g.game_short END AS game,
       CASE WHEN GROUPING(t.tier) = 1 THEN 'ALL' ELSE ISNULL(UPPER(t.tier), 'Unknown') END AS tier,
       SUM(f.completed_matches) AS completed_matches
FROM mart_competition.Fact_MatchSummary f
JOIN mart_competition.Dim_Game g       ON g.game_key = f.game_key
JOIN mart_competition.Dim_Tournament t ON t.tournament_key = f.tournament_key
GROUP BY CUBE (g.game_short, t.tier)
ORDER BY GROUPING(g.game_short), game, GROUPING(t.tier), tier;
GO
-- GROUPING SETS: only the levels we ask for (game x region, region alone, total)
SELECT CASE WHEN GROUPING(g.game_short) = 1 THEN 'ALL' ELSE g.game_short END AS game,
       CASE WHEN GROUPING(t.region) = 1 THEN 'ALL' ELSE ISNULL(t.region, 'Unknown') END AS region,
       SUM(f.total_matches) AS total_matches,
       SUM(f.canceled_matches) AS canceled_matches
FROM mart_competition.Fact_MatchSummary f
JOIN mart_competition.Dim_Game g       ON g.game_key = f.game_key
JOIN mart_competition.Dim_Tournament t ON t.tournament_key = f.tournament_key
GROUP BY GROUPING SETS ((g.game_short, t.region), (t.region), ())
ORDER BY GROUPING(t.region), region, GROUPING(g.game_short), game;
GO

/* ---------- OP9. OLAP RANKING: top 3 teams per game in S/A tier (team mart) ---------- */
WITH team_stats AS (
    SELECT g.game_short AS game, t.team_name,
           SUM(f.matches) AS matches, SUM(f.wins) AS wins,
           CAST(100.0 * SUM(f.wins) / SUM(f.matches) AS DECIMAL(5, 1)) AS win_rate_pct
    FROM mart_team.Fact_TeamMonthly f
    JOIN mart_team.Dim_Team t ON t.team_key = f.team_key
    JOIN mart_team.Dim_Game g ON g.game_key = f.game_key
    WHERE f.tier IN (N'S', N'A')
    GROUP BY g.game_short, t.team_name
    HAVING SUM(f.matches) >= 20
)
, ranked AS (
    SELECT game, team_name, matches, wins, win_rate_pct,
           RANK()   OVER (PARTITION BY game ORDER BY win_rate_pct DESC) AS rank_in_game,
           NTILE(4) OVER (PARTITION BY game ORDER BY win_rate_pct DESC) AS quartile,
           COUNT(*) OVER (PARTITION BY game) AS teams_ranked
    FROM team_stats
)
SELECT game, rank_in_game, team_name, matches, wins, win_rate_pct, quartile, teams_ranked
FROM ranked
WHERE rank_in_game <= 3
ORDER BY game, rank_in_game;
GO
