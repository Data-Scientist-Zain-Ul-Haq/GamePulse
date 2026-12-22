USE GamePulse;
GO

IF OBJECT_ID('tempdb..#t') IS NOT NULL DROP TABLE #t;
CREATE TABLE #t (test_id VARCHAR(6), layer VARCHAR(30), test_name VARCHAR(120),
                 expected BIGINT, actual BIGINT);

/* ---------------- T1 load completeness ---------------- */
INSERT INTO #t SELECT 'T1.1', 'Load', 'Fact_Match rows = staging rows',
    (SELECT COUNT(*) FROM stg.fact_match), (SELECT COUNT(*) FROM dw.Fact_Match);
INSERT INTO #t SELECT 'T1.2', 'Load', 'Fact_MatchGame rows = staging rows',
    (SELECT COUNT(*) FROM stg.fact_match_game), (SELECT COUNT(*) FROM dw.Fact_MatchGame);
INSERT INTO #t SELECT 'T1.3', 'Load', 'Dim_Team rows = staging rows + Unknown',
    (SELECT COUNT(*) + 1 FROM stg.dim_team), (SELECT COUNT(*) FROM dw.Dim_Team);
INSERT INTO #t SELECT 'T1.4', 'Load', 'Dim_Tournament rows = staging rows',
    (SELECT COUNT(*) FROM stg.dim_tournament), (SELECT COUNT(*) FROM dw.Dim_Tournament);
INSERT INTO #t SELECT 'T1.5', 'Load', 'Fact_TeamMatch = 2 x decided completed matches',
    (SELECT 2 * COUNT(*) FROM dw.Fact_Match WHERE is_completed = 1 AND team1_key <> -1 AND team2_key <> -1
                                             AND (winner_team_key IS NOT NULL OR is_draw = 1)),
    (SELECT COUNT(*) FROM dw.Fact_TeamMatch);
INSERT INTO #t SELECT 'T1.6', 'Load', 'rpt.Fact_Match view rows = dw rows',
    (SELECT COUNT(*) FROM dw.Fact_Match), (SELECT COUNT(*) FROM rpt.Fact_Match);
INSERT INTO #t SELECT 'T1.7', 'Load', 'rpt.Fact_TeamMatch view rows = dw rows',
    (SELECT COUNT(*) FROM dw.Fact_TeamMatch), (SELECT COUNT(*) FROM rpt.Fact_TeamMatch);

/* ---------------- T2 grain ---------------- */
INSERT INTO #t SELECT 'T2.1', 'Grain', 'Fact_Match: one row per match_id', 0,
    (SELECT COUNT(*) FROM (SELECT match_id FROM dw.Fact_Match GROUP BY match_id HAVING COUNT(*) > 1) x);
INSERT INTO #t SELECT 'T2.2', 'Grain', 'Fact_MatchGame: one row per game id', 0,
    (SELECT COUNT(*) FROM (SELECT game_match_id FROM dw.Fact_MatchGame GROUP BY game_match_id HAVING COUNT(*) > 1) x);
INSERT INTO #t SELECT 'T2.3', 'Grain', 'Fact_TeamMatch: one row per team per match', 0,
    (SELECT COUNT(*) FROM (SELECT match_key, team_key FROM dw.Fact_TeamMatch GROUP BY match_key, team_key HAVING COUNT(*) > 1) x);
INSERT INTO #t SELECT 'T2.4', 'Grain', 'Fact_TeamMatch: exactly 2 rows per match', 0,
    (SELECT COUNT(*) FROM (SELECT match_key FROM dw.Fact_TeamMatch GROUP BY match_key HAVING COUNT(*) <> 2) x);
INSERT INTO #t SELECT 'T2.5', 'Grain', 'Dim_Team: one row per source team id', 0,
    (SELECT COUNT(*) FROM (SELECT team_id FROM dw.Dim_Team GROUP BY team_id HAVING COUNT(*) > 1) x);

/* ---------------- T3 keys ---------------- */
INSERT INTO #t SELECT 'T3.1', 'Keys', 'Fact_Match: no NULL dimension key', 0,
    (SELECT COUNT(*) FROM dw.Fact_Match WHERE game_key IS NULL OR date_key IS NULL OR tournament_key IS NULL
                                             OR team1_key IS NULL OR team2_key IS NULL);
INSERT INTO #t SELECT 'T3.2', 'Keys', 'Fact_Match: every date_key exists in Dim_Date', 0,
    (SELECT COUNT(*) FROM dw.Fact_Match f WHERE NOT EXISTS (SELECT 1 FROM dw.Dim_Date d WHERE d.date_key = f.date_key));
INSERT INTO #t SELECT 'T3.3', 'Keys', 'Fact_MatchGame: every match_key exists in Fact_Match', 0,
    (SELECT COUNT(*) FROM dw.Fact_MatchGame g WHERE NOT EXISTS (SELECT 1 FROM dw.Fact_Match f WHERE f.match_key = g.match_key));
INSERT INTO #t SELECT 'T3.4', 'Keys', 'All 19 foreign keys from 02_create_warehouse exist', 19,
    (SELECT COUNT(*) FROM sys.foreign_keys WHERE SCHEMA_NAME(schema_id) = 'dw');
INSERT INTO #t SELECT 'T3.5', 'Keys', 'Untrusted / disabled foreign keys', 0,
    (SELECT COUNT(*) FROM sys.foreign_keys WHERE SCHEMA_NAME(schema_id) = 'dw' AND (is_disabled = 1 OR is_not_trusted = 1));

/* ---------------- T4 business rules ---------------- */
INSERT INTO #t SELECT 'T4.1', 'Business rule', 'Winner is one of the two teams', 0,
    (SELECT COUNT(*) FROM dw.Fact_Match WHERE winner_team_key IS NOT NULL AND winner_team_key NOT IN (team1_key, team2_key));
INSERT INTO #t SELECT 'T4.2', 'Business rule', 'Canceled / upcoming matches have no score', 0,
    (SELECT COUNT(*) FROM dw.Fact_Match WHERE is_completed = 0 AND (team1_score IS NOT NULL OR team2_score IS NOT NULL));
INSERT INTO #t SELECT 'T4.3', 'Business rule', 'Non-completed matches have no winner', 0,
    (SELECT COUNT(*) FROM dw.Fact_Match WHERE is_completed = 0 AND winner_team_key IS NOT NULL);
INSERT INTO #t SELECT 'T4.4', 'Business rule', 'Draws have no winner', 0,
    (SELECT COUNT(*) FROM dw.Fact_Match WHERE is_draw = 1 AND winner_team_key IS NOT NULL);
INSERT INTO #t SELECT 'T4.5', 'Business rule', 'Winner never has the lower score', 0,
    (SELECT COUNT(*) FROM dw.Fact_Match
     WHERE winner_team_key IS NOT NULL AND team1_score IS NOT NULL AND team2_score IS NOT NULL
       AND ((winner_team_key = team1_key AND team1_score < team2_score)
         OR (winner_team_key = team2_key AND team2_score < team1_score)));
INSERT INTO #t SELECT 'T4.6', 'Business rule', 'Total wins = total losses', (SELECT SUM(CAST(is_loss AS INT)) FROM dw.Fact_TeamMatch),
    (SELECT SUM(CAST(is_win AS INT)) FROM dw.Fact_TeamMatch);
INSERT INTO #t SELECT 'T4.7', 'Business rule', 'Score <> finished maps only when flagged maps_incomplete', 0,
    (SELECT COUNT(*) FROM dw.Fact_Match f
     JOIN (SELECT match_key, SUM(CAST(is_finished AS INT)) AS n FROM dw.Fact_MatchGame GROUP BY match_key) g
       ON g.match_key = f.match_key
     WHERE f.is_completed = 1 AND f.is_forfeit = 0 AND f.team1_score IS NOT NULL
       AND f.team1_score + f.team2_score <> g.n
       AND ISNULL(f.dq_flag, N'') NOT LIKE N'%maps_incomplete%');
INSERT INTO #t SELECT 'T4.8', 'Business rule', 'Every forfeit is a canceled match', 0,
    (SELECT COUNT(*) FROM dw.Fact_Match WHERE is_forfeit = 1 AND [status] <> 'canceled');
INSERT INTO #t SELECT 'T4.9', 'Business rule', 'Durations between 10 min and 24 h', 0,
    (SELECT COUNT(*) FROM dw.Fact_Match WHERE duration_minutes < 10 OR duration_minutes > 1440);

/* ---------------- T5 dimensions ---------------- */
INSERT INTO #t SELECT 'T5.1', 'Dimension', 'Unknown team member (-1) exists', 1,
    (SELECT COUNT(*) FROM dw.Dim_Team WHERE team_key = -1);
INSERT INTO #t SELECT 'T5.2', 'Dimension', 'Unknown date member (-1) exists', 1,
    (SELECT COUNT(*) FROM dw.Dim_Date WHERE date_key = -1);
INSERT INTO #t SELECT 'T5.3', 'Dimension', 'Calendar has no missing day (whole years)',
    (SELECT DATEDIFF(DAY, MIN(full_date), MAX(full_date)) + 1 FROM dw.Dim_Date WHERE date_key <> -1),
    (SELECT COUNT(*) FROM dw.Dim_Date WHERE date_key <> -1);
INSERT INTO #t SELECT 'T5.4', 'Dimension', 'Calendar starts on 1 Jan and ends on 31 Dec', 2,
    (SELECT CASE WHEN MONTH(MIN(full_date)) = 1 AND DAY(MIN(full_date)) = 1 THEN 1 ELSE 0 END
          + CASE WHEN MONTH(MAX(full_date)) = 12 AND DAY(MAX(full_date)) = 31 THEN 1 ELSE 0 END
     FROM dw.Dim_Date WHERE date_key <> -1);
INSERT INTO #t SELECT 'T5.5', 'Dimension', 'Each team belongs to exactly one game', 0,
    (SELECT COUNT(*) FROM stg.dim_team WHERE appears_in_games > 1);
INSERT INTO #t SELECT 'T5.6', 'Dimension', 'Every tournament has a hierarchy path (league, series)', 0,
    (SELECT COUNT(*) FROM rpt.Dim_Tournament WHERE league_name = N'Unknown' OR series_name = N'Unknown');

/* ---------------- T6 data marts ---------------- */
INSERT INTO #t SELECT 'T6.1', 'Data mart', 'mart_competition total matches = dw',
    (SELECT COUNT(*) FROM dw.Fact_Match), (SELECT SUM(total_matches) FROM mart_competition.Fact_MatchSummary);
INSERT INTO #t SELECT 'T6.2', 'Data mart', 'mart_competition completed = dw',
    (SELECT COUNT(*) FROM dw.Fact_Match WHERE is_completed = 1), (SELECT SUM(completed_matches) FROM mart_competition.Fact_MatchSummary);
INSERT INTO #t SELECT 'T6.3', 'Data mart', 'mart_competition maps played = dw',
    (SELECT COUNT(*) FROM dw.Fact_MatchGame WHERE is_finished = 1), (SELECT SUM(games_played) FROM mart_competition.Fact_MatchSummary);
INSERT INTO #t SELECT 'T6.4', 'Data mart', 'mart_team monthly rows reconcile with dw',
    (SELECT COUNT(*) FROM dw.Fact_TeamMatch), (SELECT SUM(matches) FROM mart_team.Fact_TeamMonthly);
INSERT INTO #t SELECT 'T6.5', 'Data mart', 'mart_team head-to-head reconciles with dw',
    (SELECT COUNT(*) FROM dw.Fact_TeamMatch), (SELECT SUM(meetings) FROM mart_team.Fact_HeadToHead);
INSERT INTO #t SELECT 'T6.6', 'Data mart', 'mart_team months all exist in the calendar', 0,
    (SELECT COUNT(*) FROM mart_team.Fact_TeamMonthly f WHERE NOT EXISTS (SELECT 1 FROM dw.Dim_Date d WHERE d.date_key = f.month_key));

/* ---------------- T7 dashboard KPIs (values shown on the Overview page) ---------------- */
INSERT INTO #t SELECT 'T7.1', 'Dashboard KPI', 'Total matches card = 55,750', 55750, (SELECT COUNT(*) FROM rpt.Fact_Match);
INSERT INTO #t SELECT 'T7.2', 'Dashboard KPI', 'Completed card = 51,895', 51895, (SELECT SUM(is_completed) FROM rpt.Fact_Match);
INSERT INTO #t SELECT 'T7.3', 'Dashboard KPI', 'Canceled card = 3,494', 3494, (SELECT COUNT(*) FROM rpt.Fact_Match WHERE status_group = N'Canceled');
INSERT INTO #t SELECT 'T7.4', 'Dashboard KPI', 'Upcoming card = 360', 360, (SELECT COUNT(*) FROM rpt.Fact_Match WHERE status_group IN (N'Upcoming', N'Running'));
INSERT INTO #t SELECT 'T7.5', 'Dashboard KPI', 'Active teams card = 3,814', 3814, (SELECT COUNT(DISTINCT team_key) FROM rpt.Fact_TeamMatch);
INSERT INTO #t SELECT 'T7.6', 'Dashboard KPI', 'Tournaments card = 4,518', 4518, (SELECT COUNT(DISTINCT tournament_key) FROM rpt.Fact_Match);

/* ---------------- T8 data quality ---------------- */
INSERT INTO #t SELECT 'T8.1', 'Data quality', 'Flagged rows under 10% (x1000 = per-mille)', 100,
    (SELECT CASE WHEN 1000 * SUM(has_dq_flag) / COUNT(*) < 100 THEN 100 ELSE 1000 * SUM(has_dq_flag) / COUNT(*) END FROM rpt.Fact_Match);
INSERT INTO #t SELECT 'T8.2', 'Data quality', 'Overdue "upcoming" matches (expected small: <= 5)', 5,
    (SELECT CASE WHEN COUNT(*) <= 5 THEN 5 ELSE COUNT(*) END FROM rpt.Fact_Match WHERE status_group = N'Overdue');

/* ---------------- result ---------------- */
SELECT test_id, layer, test_name, expected, actual,
       CASE WHEN expected = actual THEN 'PASS' ELSE 'FAIL' END AS result
FROM #t
ORDER BY CAST(SUBSTRING(test_id, 2, CHARINDEX('.', test_id) - 2) AS INT),
         CAST(SUBSTRING(test_id, CHARINDEX('.', test_id) + 1, 5) AS INT);

SELECT COUNT(*) AS tests,
       SUM(CASE WHEN expected = actual THEN 1 ELSE 0 END) AS passed,
       SUM(CASE WHEN expected <> actual THEN 1 ELSE 0 END) AS failed
FROM #t;
GO
