USE GamePulse;
GO

IF SCHEMA_ID(N'rpt') IS NULL
    EXEC (N'CREATE SCHEMA rpt');
GO

/* ---------------- DIMENSIONS ---------------- */

CREATE OR ALTER VIEW rpt.Dim_Game AS
SELECT game_key,
       game_name,
       CASE WHEN game_name = N'Counter-Strike' THEN N'CS2' ELSE game_name END AS game_short
FROM dw.Dim_Game;
GO

CREATE OR ALTER VIEW rpt.Dim_League AS
SELECT league_key, league_name
FROM dw.Dim_League;
GO

CREATE OR ALTER VIEW rpt.Dim_Series AS
SELECT series_key, series_full_name AS series_name, series_year, series_season
FROM dw.Dim_Series;
GO

CREATE OR ALTER VIEW rpt.Dim_Tournament AS
SELECT t.tournament_key,
       t.tournament_name,
       CONCAT(l.league_name, N' - ', s.series_full_name, N' - ', t.tournament_name) AS tournament_full_name,
       ISNULL(l.league_name, N'Unknown')      AS league_name,     -- for the Tier > League > Series > Tournament hierarchy
       ISNULL(s.series_full_name, N'Unknown') AS series_name,
       t.tournament_type,
       ISNULL(UPPER(t.tier), N'Unknown') AS tier,
       CASE LOWER(t.tier) WHEN 's' THEN 1 WHEN 'a' THEN 2 WHEN 'b' THEN 3
                          WHEN 'c' THEN 4 WHEN 'd' THEN 5 ELSE 9 END AS tier_sort,
       t.region,
       t.country,
       t.prizepool,
       t.has_bracket
FROM dw.Dim_Tournament t
OUTER APPLY (SELECT TOP 1 f.league_key, f.series_key
             FROM dw.Fact_Match f
             WHERE f.tournament_key = t.tournament_key) k
LEFT JOIN dw.Dim_League l ON l.league_key = k.league_key
LEFT JOIN dw.Dim_Series s ON s.series_key = k.series_key;
GO

-- Unknown (-1) row is left out so Power BI can mark this as the date table.
CREATE OR ALTER VIEW rpt.Dim_Date AS
SELECT date_key,
       full_date,
       calendar_year,
       calendar_quarter,
       CONCAT(N'Q', calendar_quarter) AS quarter_label,
       calendar_month,
       month_name,
       LEFT(month_name, 3) AS month_short,
       DATEFROMPARTS(calendar_year, calendar_month, 1) AS month_start,
       CONCAT(calendar_year, N'-', RIGHT(CONCAT(N'0', calendar_month), 2)) AS year_month,
       weekday_name,
       (DATEDIFF(DAY, '19000101', full_date) % 7) + 1 AS weekday_number,   -- Monday = 1
       CAST(is_weekend AS INT) AS is_weekend,
       CASE WHEN full_date > CAST(GETDATE() AS DATE) THEN 1 ELSE 0 END AS is_future
FROM dw.Dim_Date
WHERE date_key <> -1;
GO

-- Team as "the team we are looking at"
CREATE OR ALTER VIEW rpt.Dim_Team AS
SELECT t.team_key,
       t.team_name,
       t.acronym,
       t.location AS team_location,
       ISNULL(g.game_name, N'Unknown') AS team_game     -- text only, no relationship
FROM dw.Dim_Team t
LEFT JOIN dw.Dim_Game g ON g.game_key = t.game_key;
GO

-- Same teams again, in the role of opponent (for head-to-head)
CREATE OR ALTER VIEW rpt.Dim_Opponent AS
SELECT team_key  AS opponent_team_key,
       team_name AS opponent_name,
       acronym   AS opponent_acronym,
       location  AS opponent_location
FROM dw.Dim_Team;
GO

/* ---------------- FACTS ---------------- */

CREATE OR ALTER VIEW rpt.Fact_Match AS
SELECT f.match_key,
       f.match_id,
       f.game_key, f.league_key, f.series_key, f.tournament_key, f.date_key,
       t1.team_name AS team1_name,
       t2.team_name AS team2_name,
       w.team_name  AS winner_name,
       f.team1_score,
       f.team2_score,
       CASE WHEN f.team1_score IS NOT NULL AND f.team2_score IS NOT NULL
            THEN CONCAT(f.team1_score, N' - ', f.team2_score) END AS score_text,
       f.[status],
       CASE WHEN f.[status] = 'finished' THEN N'Completed'
            WHEN f.[status] = 'canceled' THEN N'Canceled'
            WHEN f.[status] = 'running'  THEN N'Running'
            WHEN f.[status] = 'not_started' AND f.scheduled_at < n.cutoff THEN N'Overdue'
            WHEN f.[status] = 'not_started' THEN N'Upcoming'
            ELSE N'Other' END AS status_group,
       f.number_of_games,
       CONCAT(N'Best of ', f.number_of_games) AS match_format,
       f.scheduled_at,
       f.begin_at,
       f.duration_minutes,
       CAST(f.is_completed   AS INT) AS is_completed,
       CAST(f.is_draw        AS INT) AS is_draw,
       CAST(f.is_forfeit     AS INT) AS is_forfeit,
       CAST(f.is_rescheduled AS INT) AS is_rescheduled,
       CASE WHEN f.dq_flag IS NULL THEN 0 ELSE 1 END AS has_dq_flag,
       f.dq_flag
FROM dw.Fact_Match f
CROSS JOIN (SELECT DATEADD(DAY, -1, MAX(begin_at)) AS cutoff
            FROM dw.Fact_Match
            WHERE is_completed = 1) n
LEFT JOIN dw.Dim_Team t1 ON t1.team_key = f.team1_key
LEFT JOIN dw.Dim_Team t2 ON t2.team_key = f.team2_key
LEFT JOIN dw.Dim_Team w  ON w.team_key  = f.winner_team_key;
GO

CREATE OR ALTER VIEW rpt.Fact_TeamMatch AS
SELECT tm.team_match_key,
       tm.match_key,
       tm.team_key,
       tm.opponent_team_key,
       tm.game_key, tm.date_key, tm.tournament_key,
       fm.league_key, fm.series_key,
       tm.side,
       CASE WHEN tm.is_win = 1 THEN N'Win' WHEN tm.is_loss = 1 THEN N'Loss' ELSE N'Draw' END AS result,
       CAST(tm.is_win     AS INT) AS is_win,
       CAST(tm.is_loss    AS INT) AS is_loss,
       CAST(tm.is_draw    AS INT) AS is_draw,
       CAST(tm.is_forfeit AS INT) AS is_forfeit,
       tm.games_won,
       tm.games_lost
FROM dw.Fact_TeamMatch tm
JOIN dw.Fact_Match fm ON fm.match_key = tm.match_key;
GO

CREATE OR ALTER VIEW rpt.Fact_MatchGame AS
SELECT g.match_game_key,
       g.match_key,
       g.game_key, g.date_key,
       fm.tournament_key, fm.league_key, fm.series_key,
       g.position AS game_number,
       g.[status],
       CAST(g.length_seconds / 60.0 AS DECIMAL(9, 2)) AS length_minutes,
       CAST(g.is_finished AS INT) AS is_finished,
       CAST(g.is_forfeit  AS INT) AS is_forfeit
FROM dw.Fact_MatchGame g
JOIN dw.Fact_Match fm ON fm.match_key = g.match_key;
GO

/* ---------------- CHECK ---------------- */
SELECT 'rpt.Fact_Match' AS view_name, COUNT(*) AS rows_in_view, (SELECT COUNT(*) FROM dw.Fact_Match) AS rows_in_dw FROM rpt.Fact_Match
UNION ALL SELECT 'rpt.Fact_TeamMatch', COUNT(*), (SELECT COUNT(*) FROM dw.Fact_TeamMatch) FROM rpt.Fact_TeamMatch
UNION ALL SELECT 'rpt.Fact_MatchGame', COUNT(*), (SELECT COUNT(*) FROM dw.Fact_MatchGame) FROM rpt.Fact_MatchGame
UNION ALL SELECT 'Facts dated Unknown (should be 0)',
       (SELECT COUNT(*) FROM dw.Fact_Match WHERE date_key = -1), 0;
GO
