USE GamePulse;
GO

/* ---------------- DIMENSIONS ---------------- */

INSERT INTO dw.Dim_Game (game_id, game_name, game_slug)
SELECT game_id, game_name, game_slug
FROM stg.dim_game;

INSERT INTO dw.Dim_League (league_id, league_name, league_slug, league_url)
SELECT league_id, league_name, league_slug, league_url
FROM stg.dim_league;

INSERT INTO dw.Dim_Series (series_id, series_name, series_full_name, series_year,
                           series_season, series_begin_at, series_end_at)
SELECT series_id, series_name, series_full_name, series_year,
       series_season, series_begin_at, series_end_at
FROM stg.dim_series;

INSERT INTO dw.Dim_Tournament (tournament_id, tournament_name, tournament_type, country, region,
                               tier, prizepool, has_bracket, tournament_begin_at, tournament_end_at)
SELECT tournament_id, tournament_name, tournament_type,
       ISNULL(country, N'Unknown'), ISNULL(region, N'Unknown'),
       tier, prizepool, has_bracket, tournament_begin_at, tournament_end_at
FROM stg.dim_tournament;
GO

-- Unknown member for teams (matches with a missing opponent)
SET IDENTITY_INSERT dw.Dim_Team ON;
INSERT INTO dw.Dim_Team (team_key, team_id, team_name, acronym, team_slug, location, game_key)
VALUES (-1, -1, N'Unknown', NULL, N'unknown', N'Unknown', NULL);
SET IDENTITY_INSERT dw.Dim_Team OFF;
GO

INSERT INTO dw.Dim_Team (team_id, team_name, acronym, team_slug, location, game_key)
SELECT t.team_id, t.team_name, t.acronym, t.team_slug, ISNULL(t.location, N'Unknown'), g.game_key
FROM stg.dim_team t
LEFT JOIN dw.Dim_Game g ON g.game_id = t.game_id;
GO

-- Unknown member for dates (matches with no scheduled or begin time)
INSERT INTO dw.Dim_Date (date_key, full_date, calendar_year, calendar_quarter, calendar_month,
                         month_name, day_of_month, weekday_name, is_weekend)
VALUES (-1, NULL, NULL, NULL, NULL, N'Unknown', NULL, N'Unknown', NULL);

INSERT INTO dw.Dim_Date (date_key, full_date, calendar_year, calendar_quarter, calendar_month,
                         month_name, day_of_month, weekday_name, is_weekend)
SELECT date_key, full_date, [year], [quarter], [month], month_name, [day], weekday_name, is_weekend
FROM stg.dim_date;
GO

-- Complete the date dimension to whole calendar years (1 Jan of the first year to
-- 31 Dec of the last year). Standard practice: every day exists, so month- and
-- year-level keys (e.g. 20250101) used by the data marts always find a row.
WITH bounds AS (
    SELECT DATEFROMPARTS(YEAR(MIN(full_date)), 1, 1)  AS first_day,
           DATEFROMPARTS(YEAR(MAX(full_date)), 12, 31) AS last_day
    FROM dw.Dim_Date
    WHERE date_key <> -1
), numbers AS (
    SELECT TOP (SELECT DATEDIFF(DAY, first_day, last_day) + 1 FROM bounds)
           ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS n
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
), days AS (
    SELECT DATEADD(DAY, n, (SELECT first_day FROM bounds)) AS d FROM numbers
)
INSERT INTO dw.Dim_Date (date_key, full_date, calendar_year, calendar_quarter, calendar_month,
                         month_name, day_of_month, weekday_name, is_weekend)
SELECT CONVERT(INT, CONVERT(CHAR(8), d, 112)), d, YEAR(d), DATEPART(QUARTER, d), MONTH(d),
       DATENAME(MONTH, d), DAY(d), DATENAME(WEEKDAY, d),
       CASE WHEN DATENAME(WEEKDAY, d) IN ('Saturday', 'Sunday') THEN 1 ELSE 0 END
FROM days
WHERE NOT EXISTS (SELECT 1 FROM dw.Dim_Date x WHERE x.full_date = days.d);
GO

/* ---------------- FACT_MATCH ---------------- */

INSERT INTO dw.Fact_Match (
    match_id, game_key, league_key, series_key, tournament_key, date_key,
    team1_key, team2_key, winner_team_key,
    match_name, [status], match_type, number_of_games,
    scheduled_at, begin_at, end_at,
    team1_score, team2_score, duration_minutes,
    is_completed, is_draw, is_forfeit, is_rescheduled, dq_flag)
SELECT
    m.match_id,
    dg.game_key,
    dl.league_key,
    ds.series_key,
    dt.tournament_key,
    ISNULL(dd.date_key, -1),
    ISNULL(t1.team_key, -1),
    ISNULL(t2.team_key, -1),
    w.team_key,
    m.match_name, m.[status], m.match_type, m.number_of_games,
    m.scheduled_at, m.begin_at, m.end_at,
    m.team1_score, m.team2_score,
    CASE WHEN m.is_completed = 1
              AND m.begin_at IS NOT NULL AND m.end_at IS NOT NULL
              -- a real match lasts at least 10 minutes and less than a day;
              -- shorter values are timestamp errors in the source, so they are left NULL
              AND DATEDIFF(MINUTE, m.begin_at, m.end_at) BETWEEN 10 AND 1440
         THEN DATEDIFF(MINUTE, m.begin_at, m.end_at) END,
    ISNULL(m.is_completed, 0),
    -- the source sometimes says draw = true but also gives a winner and a 2-1 score:
    -- the winner is trusted and the row is flagged
    CASE WHEN w.team_key IS NOT NULL THEN 0 ELSE ISNULL(m.is_draw, 0) END,
    ISNULL(m.is_forfeit, 0), ISNULL(m.is_rescheduled, 0),
    CASE WHEN w.team_key IS NOT NULL AND m.is_draw = 1
         THEN ISNULL(m.dq_flag + N';', N'') + N'draw_with_winner'
         ELSE m.dq_flag END
FROM stg.fact_match m
JOIN dw.Dim_Game       dg ON dg.game_id       = m.game_id
JOIN dw.Dim_League     dl ON dl.league_id     = m.league_id
JOIN dw.Dim_Series     ds ON ds.series_id     = m.series_id
JOIN dw.Dim_Tournament dt ON dt.tournament_id = m.tournament_id
LEFT JOIN dw.Dim_Date  dd ON dd.date_key      = m.date_key
LEFT JOIN dw.Dim_Team  t1 ON t1.team_id       = m.team1_id
LEFT JOIN dw.Dim_Team  t2 ON t2.team_id       = m.team2_id
LEFT JOIN dw.Dim_Team  w  ON w.team_id        = m.winner_team_id;
GO

/* ---------------- FACT_MATCHGAME ---------------- */

INSERT INTO dw.Fact_MatchGame (
    game_match_id, match_key, game_key, date_key, winner_team_key,
    position, [status], length_seconds, begin_at, end_at,
    is_finished, is_forfeit, dq_flag)
SELECT
    g.game_match_id,
    fm.match_key,
    fm.game_key,
    fm.date_key,
    w.team_key,
    g.position, g.[status],
    CASE WHEN g.length_seconds > 0 AND g.length_seconds <= 14400 THEN g.length_seconds END,
    g.begin_at, g.end_at,
    ISNULL(g.is_finished, 0), ISNULL(g.is_forfeit, 0),
    g.dq_flag
FROM stg.fact_match_game g
JOIN dw.Fact_Match    fm ON fm.match_id = g.match_id
LEFT JOIN dw.Dim_Team w  ON w.team_id   = g.winner_team_id;
GO

/* Flag matches whose score does not match the maps the source recorded
   (e.g. 3-0 in a best-of-5 but only 2 maps sent). Kept, not deleted. */
UPDATE fm
SET dq_flag = ISNULL(fm.dq_flag + N';', N'') + N'maps_incomplete'
FROM dw.Fact_Match fm
JOIN (SELECT match_key, SUM(CAST(is_finished AS INT)) AS finished_maps
      FROM dw.Fact_MatchGame GROUP BY match_key) g ON g.match_key = fm.match_key
WHERE fm.is_completed = 1 AND fm.is_forfeit = 0 AND fm.team1_score IS NOT NULL
  AND fm.team1_score + fm.team2_score <> g.finished_maps;
GO

/* ---------------- FACT_TEAMMATCH ---------------- */
-- Only completed matches with both teams known and a clear outcome (a winner or a draw).

INSERT INTO dw.Fact_TeamMatch (
    match_key, team_key, opponent_team_key, game_key, date_key, tournament_key,
    side, is_win, is_loss, is_draw, is_forfeit, games_won, games_lost)
SELECT fm.match_key, fm.team1_key, fm.team2_key, fm.game_key, fm.date_key, fm.tournament_key,
       N'team1',
       CASE WHEN fm.winner_team_key = fm.team1_key THEN 1 ELSE 0 END,
       CASE WHEN fm.winner_team_key IS NOT NULL AND fm.winner_team_key <> fm.team1_key THEN 1 ELSE 0 END,
       fm.is_draw, fm.is_forfeit, fm.team1_score, fm.team2_score
FROM dw.Fact_Match fm
WHERE fm.is_completed = 1 AND fm.team1_key <> -1 AND fm.team2_key <> -1
  AND (fm.winner_team_key IS NOT NULL OR fm.is_draw = 1)
UNION ALL
SELECT fm.match_key, fm.team2_key, fm.team1_key, fm.game_key, fm.date_key, fm.tournament_key,
       N'team2',
       CASE WHEN fm.winner_team_key = fm.team2_key THEN 1 ELSE 0 END,
       CASE WHEN fm.winner_team_key IS NOT NULL AND fm.winner_team_key <> fm.team2_key THEN 1 ELSE 0 END,
       fm.is_draw, fm.is_forfeit, fm.team2_score, fm.team1_score
FROM dw.Fact_Match fm
WHERE fm.is_completed = 1 AND fm.team1_key <> -1 AND fm.team2_key <> -1
  AND (fm.winner_team_key IS NOT NULL OR fm.is_draw = 1);
GO
