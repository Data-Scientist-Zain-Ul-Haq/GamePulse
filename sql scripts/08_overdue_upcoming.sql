USE GamePulse;
GO

/* ---------- Part A1. How many not_started matches are overdue, per game ---------- */
WITH data_now AS (
    SELECT DATEADD(DAY, -1, MAX(begin_at)) AS cutoff
    FROM dw.Fact_Match
    WHERE is_completed = 1
)
SELECT g.game_name,
       SUM(CASE WHEN f.scheduled_at <  n.cutoff THEN 1 ELSE 0 END) AS overdue,
       SUM(CASE WHEN f.scheduled_at >= n.cutoff THEN 1 ELSE 0 END) AS truly_upcoming,
       MIN(f.scheduled_at) AS oldest_scheduled
FROM dw.Fact_Match f
JOIN dw.Dim_Game g ON g.game_key = f.game_key
CROSS JOIN data_now n
WHERE f.[status] = 'not_started'
GROUP BY g.game_name
ORDER BY g.game_name;
GO

/* ---------- Part A2. List of the overdue matches ---------- */
WITH data_now AS (
    SELECT DATEADD(DAY, -1, MAX(begin_at)) AS cutoff
    FROM dw.Fact_Match
    WHERE is_completed = 1
)
SELECT f.scheduled_at,
       g.game_name,
       ISNULL(t1.team_name, N'TBD') AS team1,
       ISNULL(t2.team_name, N'TBD') AS team2,
       DATEDIFF(DAY, f.scheduled_at, n.cutoff) AS days_overdue
FROM dw.Fact_Match f
JOIN dw.Dim_Game g ON g.game_key = f.game_key
LEFT JOIN dw.Dim_Team t1 ON t1.team_key = f.team1_key
LEFT JOIN dw.Dim_Team t2 ON t2.team_key = f.team2_key
CROSS JOIN data_now n
WHERE f.[status] = 'not_started' AND f.scheduled_at < n.cutoff
ORDER BY f.scheduled_at;
GO

/* ---------- Part B. Status groups in the reporting view (created in 05) ---------- */
SELECT status_group, COUNT(*) AS matches
FROM rpt.Fact_Match
GROUP BY status_group
ORDER BY matches DESC;
GO
