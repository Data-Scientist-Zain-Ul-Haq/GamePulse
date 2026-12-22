USE GamePulse;
GO

-- 1) Row counts: warehouse vs staging (Dim_Team and Dim_Date have +1 'Unknown' row)
SELECT table_name, rows_in_dw, expected_rows,
       CASE WHEN rows_in_dw = expected_rows THEN 'OK' ELSE 'MISMATCH' END AS result
FROM (
    SELECT 'Dim_Game' AS table_name,       (SELECT COUNT(*) FROM dw.Dim_Game) AS rows_in_dw,        (SELECT COUNT(*) FROM stg.dim_game) AS expected_rows
    UNION ALL SELECT 'Dim_League',         (SELECT COUNT(*) FROM dw.Dim_League),                    (SELECT COUNT(*) FROM stg.dim_league)
    UNION ALL SELECT 'Dim_Series',         (SELECT COUNT(*) FROM dw.Dim_Series),                    (SELECT COUNT(*) FROM stg.dim_series)
    UNION ALL SELECT 'Dim_Tournament',     (SELECT COUNT(*) FROM dw.Dim_Tournament),                (SELECT COUNT(*) FROM stg.dim_tournament)
    UNION ALL SELECT 'Dim_Team (+Unknown)',(SELECT COUNT(*) FROM dw.Dim_Team),                      (SELECT COUNT(*) + 1 FROM stg.dim_team)
    UNION ALL SELECT 'Dim_Date (whole years +Unknown)',(SELECT COUNT(*) FROM dw.Dim_Date),
           (SELECT DATEDIFF(DAY, DATEFROMPARTS(MIN([year]), 1, 1), DATEFROMPARTS(MAX([year]), 12, 31)) + 2 FROM stg.dim_date)
    UNION ALL SELECT 'Fact_Match',         (SELECT COUNT(*) FROM dw.Fact_Match),                    (SELECT COUNT(*) FROM stg.fact_match)
    UNION ALL SELECT 'Fact_MatchGame',     (SELECT COUNT(*) FROM dw.Fact_MatchGame),                (SELECT COUNT(*) FROM stg.fact_match_game)
    UNION ALL SELECT 'Fact_TeamMatch (2 per result match)', (SELECT COUNT(*) FROM dw.Fact_TeamMatch),
           (SELECT 2 * COUNT(*) FROM dw.Fact_Match
            WHERE is_completed = 1 AND team1_key <> -1 AND team2_key <> -1
              AND (winner_team_key IS NOT NULL OR is_draw = 1))
) AS counts;
GO

-- 2) Business-rule checks (expected values are computed from staging)
SELECT check_name, actual, expected,
       CASE WHEN actual = expected THEN 'OK' ELSE 'REVIEW' END AS result
FROM (
    SELECT 'Winner is not one of the two teams' AS check_name,
           (SELECT COUNT(*) FROM dw.Fact_Match
            WHERE winner_team_key IS NOT NULL
              AND winner_team_key NOT IN (team1_key, team2_key)) AS actual, 0 AS expected
    UNION ALL SELECT 'Scores present on a non-completed match',
           (SELECT COUNT(*) FROM dw.Fact_Match
            WHERE is_completed = 0 AND (team1_score IS NOT NULL OR team2_score IS NOT NULL)), 0
    UNION ALL SELECT 'Completed, not a draw, but no winner (flagged)',
           (SELECT COUNT(*) FROM dw.Fact_Match
            WHERE is_completed = 1 AND is_draw = 0 AND winner_team_key IS NULL),
           (SELECT COUNT(*) FROM stg.fact_match
            WHERE is_completed = 1 AND is_draw = 0 AND winner_team_id IS NULL)
    UNION ALL SELECT 'Matches using the Unknown team',
           (SELECT COUNT(*) FROM dw.Fact_Match WHERE team1_key = -1 OR team2_key = -1),
           (SELECT COUNT(*) FROM stg.fact_match WHERE team1_id IS NULL OR team2_id IS NULL)
    UNION ALL SELECT 'Matches using the Unknown date',
           (SELECT COUNT(*) FROM dw.Fact_Match WHERE date_key = -1),
           (SELECT COUNT(*) FROM stg.fact_match WHERE date_key IS NULL)
    UNION ALL SELECT 'Team-match: total wins minus total losses',
           (SELECT CAST(SUM(CAST(is_win AS INT)) - SUM(CAST(is_loss AS INT)) AS INT) FROM dw.Fact_TeamMatch), 0
    UNION ALL SELECT 'Team-match: matches that do not have exactly 2 rows',
           (SELECT COUNT(*) FROM (SELECT match_key FROM dw.Fact_TeamMatch
                                  GROUP BY match_key HAVING COUNT(*) <> 2) x), 0
    UNION ALL SELECT 'Upcoming/running matches that have a score or winner',
           (SELECT COUNT(*) FROM dw.Fact_Match
            WHERE [status] IN ('not_started', 'running')
              AND (team1_score IS NOT NULL OR winner_team_key IS NOT NULL OR is_completed = 1)), 0
    UNION ALL SELECT 'Game rows whose match has a different game',
           (SELECT COUNT(*) FROM dw.Fact_MatchGame fg
            JOIN dw.Fact_Match fm ON fm.match_key = fg.match_key
            WHERE fg.game_key <> fm.game_key), 0
) AS checks;
GO

-- 3) Smoke test: overview per game
SELECT g.game_name,
       COUNT(*)                         AS total_matches,
       SUM(CAST(f.is_completed AS INT)) AS completed,
       SUM(CASE WHEN f.[status] = 'canceled' THEN 1 ELSE 0 END) AS canceled,
       SUM(CASE WHEN f.[status] IN ('not_started', 'running') THEN 1 ELSE 0 END) AS upcoming_or_running,
       SUM(CAST(f.is_draw AS INT))      AS draws,
       MIN(d.full_date)                 AS first_match,
       MAX(d.full_date)                 AS last_match,
       AVG(f.duration_minutes)          AS avg_duration_min
FROM dw.Fact_Match f
JOIN dw.Dim_Game g ON g.game_key = f.game_key
JOIN dw.Dim_Date d ON d.date_key = f.date_key
GROUP BY g.game_name
ORDER BY g.game_name;
GO
