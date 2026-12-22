
USE GamePulse;
GO

IF SCHEMA_ID(N'mart_competition') IS NULL EXEC (N'CREATE SCHEMA mart_competition');
GO
IF SCHEMA_ID(N'mart_team') IS NULL EXEC (N'CREATE SCHEMA mart_team');
GO

/* ================================================================
   MART 1: mart_competition
   ================================================================ */

CREATE OR ALTER VIEW mart_competition.Dim_Game AS
SELECT game_key, game_name,
       CASE WHEN game_name = N'Counter-Strike' THEN N'CS2' ELSE game_name END AS game_short
FROM dw.Dim_Game;
GO

CREATE OR ALTER VIEW mart_competition.Dim_Date AS
SELECT date_key, full_date, calendar_year, calendar_quarter, calendar_month, month_name, weekday_name
FROM dw.Dim_Date
WHERE date_key <> -1;
GO

CREATE OR ALTER VIEW mart_competition.Dim_Tournament AS
SELECT tournament_key, tournament_name, tier, region, country
FROM dw.Dim_Tournament;
GO

CREATE OR ALTER VIEW mart_competition.Dim_League AS
SELECT league_key, league_name FROM dw.Dim_League;
GO

DROP TABLE IF EXISTS mart_competition.Fact_MatchSummary;
GO

CREATE TABLE mart_competition.Fact_MatchSummary (
    date_key            INT NOT NULL,
    tournament_key      INT NOT NULL,
    game_key            INT NOT NULL,
    league_key          INT NOT NULL,
    series_key          INT NOT NULL,
    total_matches       INT NOT NULL,
    completed_matches   INT NOT NULL,
    canceled_matches    INT NOT NULL,
    upcoming_matches    INT NOT NULL,
    draws               INT NOT NULL,
    forfeits            INT NOT NULL,
    games_played        INT NOT NULL,   -- finished maps / games
    duration_sum_min    INT NOT NULL,   -- for a correct average: sum / count
    duration_count      INT NOT NULL,
    CONSTRAINT PK_mart_MatchSummary PRIMARY KEY (date_key, tournament_key)
);
GO

INSERT INTO mart_competition.Fact_MatchSummary
SELECT f.date_key,
       f.tournament_key,
       MIN(f.game_key),
       MIN(f.league_key),
       MIN(f.series_key),
       COUNT(*),
       SUM(CAST(f.is_completed AS INT)),
       SUM(CASE WHEN f.[status] = 'canceled' THEN 1 ELSE 0 END),
       SUM(CASE WHEN f.[status] IN ('not_started', 'running') THEN 1 ELSE 0 END),
       SUM(CAST(f.is_draw AS INT)),
       SUM(CAST(f.is_forfeit AS INT)),
       SUM(ISNULL(g.games, 0)),
       ISNULL(SUM(f.duration_minutes), 0),
       COUNT(f.duration_minutes)
FROM dw.Fact_Match f
LEFT JOIN (SELECT match_key, SUM(CAST(is_finished AS INT)) AS games
           FROM dw.Fact_MatchGame
           GROUP BY match_key) g ON g.match_key = f.match_key
GROUP BY f.date_key, f.tournament_key;
GO

/* ================================================================
   MART 2: mart_team
   ================================================================ */

CREATE OR ALTER VIEW mart_team.Dim_Team AS
SELECT t.team_key, t.team_name, t.acronym, t.location, g.game_name
FROM dw.Dim_Team t
LEFT JOIN dw.Dim_Game g ON g.game_key = t.game_key;
GO

CREATE OR ALTER VIEW mart_team.Dim_Game AS
SELECT game_key, game_name,
       CASE WHEN game_name = N'Counter-Strike' THEN N'CS2' ELSE game_name END AS game_short
FROM dw.Dim_Game;
GO

CREATE OR ALTER VIEW mart_team.Dim_Month AS      -- month level of the conformed date dimension
SELECT DISTINCT calendar_year * 10000 + calendar_month * 100 + 1 AS month_key,
       calendar_year, calendar_quarter, calendar_month, month_name
FROM dw.Dim_Date
WHERE date_key <> -1;
GO

DROP TABLE IF EXISTS mart_team.Fact_TeamMonthly;
DROP TABLE IF EXISTS mart_team.Fact_HeadToHead;
GO

CREATE TABLE mart_team.Fact_TeamMonthly (
    team_key     INT NOT NULL,
    game_key     INT NOT NULL,
    month_key    INT NOT NULL,          -- yyyymm01 = date_key of the first day of the month
    tier         NVARCHAR(20) NOT NULL,
    matches      INT NOT NULL,
    wins         INT NOT NULL,
    losses       INT NOT NULL,
    draws        INT NOT NULL,
    maps_won     INT NOT NULL,
    maps_lost    INT NOT NULL,
    CONSTRAINT PK_mart_TeamMonthly PRIMARY KEY (team_key, month_key, tier)
);
GO

INSERT INTO mart_team.Fact_TeamMonthly
SELECT tm.team_key,
       MIN(tm.game_key),
       d.calendar_year * 10000 + d.calendar_month * 100 + 1,
       ISNULL(UPPER(t.tier), N'Unknown'),
       COUNT(*),
       SUM(CAST(tm.is_win AS INT)),
       SUM(CAST(tm.is_loss AS INT)),
       SUM(CAST(tm.is_draw AS INT)),
       ISNULL(SUM(tm.games_won), 0),
       ISNULL(SUM(tm.games_lost), 0)
FROM dw.Fact_TeamMatch tm
JOIN dw.Dim_Date d       ON d.date_key = tm.date_key
JOIN dw.Dim_Tournament t ON t.tournament_key = tm.tournament_key
GROUP BY tm.team_key, d.calendar_year, d.calendar_month, ISNULL(UPPER(t.tier), N'Unknown');
GO

CREATE TABLE mart_team.Fact_HeadToHead (
    team_key            INT NOT NULL,
    opponent_team_key   INT NOT NULL,
    game_key            INT NOT NULL,
    meetings            INT NOT NULL,
    wins                INT NOT NULL,
    losses              INT NOT NULL,
    draws               INT NOT NULL,
    first_meeting_key   INT NOT NULL,
    last_meeting_key    INT NOT NULL,
    CONSTRAINT PK_mart_HeadToHead PRIMARY KEY (team_key, opponent_team_key)
);
GO

INSERT INTO mart_team.Fact_HeadToHead
SELECT team_key, opponent_team_key, MIN(game_key),
       COUNT(*),
       SUM(CAST(is_win AS INT)), SUM(CAST(is_loss AS INT)), SUM(CAST(is_draw AS INT)),
       MIN(date_key), MAX(date_key)
FROM dw.Fact_TeamMatch
GROUP BY team_key, opponent_team_key;
GO

/* ================================================================
   VALIDATION: every mart must add up to the warehouse
   ================================================================ */
SELECT check_name, mart_value, dw_value,
       CASE WHEN mart_value = dw_value THEN 'OK' ELSE 'MISMATCH' END AS result
FROM (
    SELECT 'Competition mart: total matches' AS check_name,
           (SELECT SUM(total_matches) FROM mart_competition.Fact_MatchSummary) AS mart_value,
           (SELECT COUNT(*) FROM dw.Fact_Match) AS dw_value
    UNION ALL SELECT 'Competition mart: completed matches',
           (SELECT SUM(completed_matches) FROM mart_competition.Fact_MatchSummary),
           (SELECT COUNT(*) FROM dw.Fact_Match WHERE is_completed = 1)
    UNION ALL SELECT 'Competition mart: games played',
           (SELECT SUM(games_played) FROM mart_competition.Fact_MatchSummary),
           (SELECT COUNT(*) FROM dw.Fact_MatchGame WHERE is_finished = 1)
    UNION ALL SELECT 'Team mart (monthly): team-match rows',
           (SELECT SUM(matches) FROM mart_team.Fact_TeamMonthly),
           (SELECT COUNT(*) FROM dw.Fact_TeamMatch)
    UNION ALL SELECT 'Team mart (monthly): wins = losses',
           (SELECT SUM(wins) FROM mart_team.Fact_TeamMonthly),
           (SELECT SUM(losses) FROM mart_team.Fact_TeamMonthly)
    UNION ALL SELECT 'Team mart (head-to-head): team-match rows',
           (SELECT SUM(meetings) FROM mart_team.Fact_HeadToHead),
           (SELECT COUNT(*) FROM dw.Fact_TeamMatch)
) c;
GO

SELECT 'mart_competition.Fact_MatchSummary' AS mart_table, COUNT(*) AS rows_in_mart FROM mart_competition.Fact_MatchSummary
UNION ALL SELECT 'mart_team.Fact_TeamMonthly', COUNT(*) FROM mart_team.Fact_TeamMonthly
UNION ALL SELECT 'mart_team.Fact_HeadToHead', COUNT(*) FROM mart_team.Fact_HeadToHead;
GO
