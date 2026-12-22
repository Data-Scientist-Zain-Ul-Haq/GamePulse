USE GamePulse;
GO

/* ---------- Q1. Overview per game (Dashboard 1) ---------- */
SELECT g.game_short                                             AS game,
       COUNT(*)                                                 AS total_matches,
       SUM(f.is_completed)                                      AS completed,
       SUM(CASE WHEN f.status_group = N'Canceled' THEN 1 ELSE 0 END)                AS canceled,
       SUM(CASE WHEN f.status_group IN (N'Upcoming', N'Running') THEN 1 ELSE 0 END) AS upcoming_or_running,
       SUM(f.is_draw)                                           AS draws,
       SUM(f.is_forfeit)                                        AS forfeits,
       CAST(100.0 * SUM(CASE WHEN f.status_group = N'Canceled' THEN 1 ELSE 0 END)
            / NULLIF(SUM(f.is_completed) + SUM(CASE WHEN f.status_group = N'Canceled' THEN 1 ELSE 0 END), 0)
            AS DECIMAL(5, 1))                                   AS cancel_rate_pct,
       CAST(100.0 * SUM(f.is_draw) / NULLIF(SUM(f.is_completed), 0) AS DECIMAL(5, 1)) AS draw_rate_pct,
       AVG(f.duration_minutes)                                  AS avg_duration_min,
       MIN(d.full_date)                                         AS first_match,
       MAX(CASE WHEN f.is_completed = 1 THEN d.full_date END)   AS last_completed
FROM rpt.Fact_Match f
JOIN rpt.Dim_Game g ON g.game_key = f.game_key
JOIN rpt.Dim_Date d ON d.date_key = f.date_key
GROUP BY g.game_short
ORDER BY total_matches DESC;
GO

/* ---------- Q2. Matches per year by game (year-over-year) ---------- */
SELECT d.calendar_year                                                       AS [year],
       SUM(CASE WHEN g.game_short = N'CS2'      THEN 1 ELSE 0 END)           AS cs2,
       SUM(CASE WHEN g.game_short = N'Dota 2'   THEN 1 ELSE 0 END)           AS dota2,
       SUM(CASE WHEN g.game_short = N'LoL'      THEN 1 ELSE 0 END)           AS lol,
       SUM(CASE WHEN g.game_short = N'Valorant' THEN 1 ELSE 0 END)           AS valorant,
       COUNT(*)                                                              AS all_games
FROM rpt.Fact_Match f
JOIN rpt.Dim_Game g ON g.game_key = f.game_key
JOIN rpt.Dim_Date d ON d.date_key = f.date_key
WHERE f.is_completed = 1
GROUP BY d.calendar_year
ORDER BY [year];
GO

/* ---------- Q3. Completed matches per month by game (trend) ---------- */
SELECT d.year_month,
       SUM(CASE WHEN g.game_short = N'CS2'      THEN 1 ELSE 0 END) AS cs2,
       SUM(CASE WHEN g.game_short = N'Dota 2'   THEN 1 ELSE 0 END) AS dota2,
       SUM(CASE WHEN g.game_short = N'LoL'      THEN 1 ELSE 0 END) AS lol,
       SUM(CASE WHEN g.game_short = N'Valorant' THEN 1 ELSE 0 END) AS valorant,
       COUNT(*)                                                    AS all_games
FROM rpt.Fact_Match f
JOIN rpt.Dim_Game g ON g.game_key = f.game_key
JOIN rpt.Dim_Date d ON d.date_key = f.date_key
WHERE f.is_completed = 1
GROUP BY d.year_month
ORDER BY d.year_month;
GO

/* ---------- Q4a. Top 3 tournaments per game by number of matches (Dashboard 2) ---------- */
WITH ranked AS (
    SELECT g.game_short AS game,
           t.tournament_full_name,
           t.tier,
           COUNT(*) AS matches,
           ROW_NUMBER() OVER (PARTITION BY g.game_short ORDER BY COUNT(*) DESC) AS rank_no
    FROM rpt.Fact_Match f
    JOIN rpt.Dim_Game g       ON g.game_key = f.game_key
    JOIN rpt.Dim_Tournament t ON t.tournament_key = f.tournament_key
    GROUP BY g.game_short, t.tournament_key, t.tournament_full_name, t.tier
)
SELECT game, rank_no, tournament_full_name, tier, matches
FROM ranked
WHERE rank_no <= 3
ORDER BY game, rank_no;
GO

/* ---------- Q4b. Biggest S-tier tournaments (top 10) ---------- */
SELECT TOP 10
       g.game_short AS game,
       t.tournament_full_name,
       COUNT(*) AS matches
FROM rpt.Fact_Match f
JOIN rpt.Dim_Game g       ON g.game_key = f.game_key
JOIN rpt.Dim_Tournament t ON t.tournament_key = f.tournament_key
WHERE t.tier = N'S'
GROUP BY g.game_short, t.tournament_key, t.tournament_full_name
ORDER BY matches DESC;
GO

/* ---------- Q5. Matches by tournament tier and game ---------- */
SELECT t.tier,
       SUM(CASE WHEN g.game_short = N'CS2'      THEN 1 ELSE 0 END) AS cs2,
       SUM(CASE WHEN g.game_short = N'Dota 2'   THEN 1 ELSE 0 END) AS dota2,
       SUM(CASE WHEN g.game_short = N'LoL'      THEN 1 ELSE 0 END) AS lol,
       SUM(CASE WHEN g.game_short = N'Valorant' THEN 1 ELSE 0 END) AS valorant,
       COUNT(*)                                                    AS all_games
FROM rpt.Fact_Match f
JOIN rpt.Dim_Game       g ON g.game_key       = f.game_key
JOIN rpt.Dim_Tournament t ON t.tournament_key = f.tournament_key
GROUP BY t.tier, t.tier_sort
ORDER BY t.tier_sort;
GO

/* ---------- Q6. Match format mix (share of best-of-1/2/3/5) ---------- */
SELECT g.game_short AS game,
       f.match_format,
       COUNT(*)     AS matches,
       CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY g.game_short) AS DECIMAL(5, 1)) AS share_pct
FROM rpt.Fact_Match f
JOIN rpt.Dim_Game g ON g.game_key = f.game_key
WHERE f.is_completed = 1
GROUP BY g.game_short, f.match_format
ORDER BY game, matches DESC;
GO

/* ---------- Q7. Games (maps) per match and game length ---------- */
SELECT g.game_short                                    AS game,
       COUNT(*)                                        AS games_played,
       CAST(1.0 * COUNT(*) / COUNT(DISTINCT mg.match_key) AS DECIMAL(4, 2)) AS avg_games_per_match,
       CAST(AVG(mg.length_minutes) AS DECIMAL(6, 1))  AS avg_game_length_min
FROM rpt.Fact_MatchGame mg
JOIN rpt.Dim_Game g ON g.game_key = mg.game_key
WHERE mg.is_finished = 1
GROUP BY g.game_short
ORDER BY game;
GO

/* ---------- Q8. Top 5 teams per game by win rate, min 30 matches (Dashboard 3) ---------- */
WITH team_stats AS (
    SELECT g.game_short AS game,
           t.team_key,
           t.team_name,
           COUNT(*)        AS matches,
           SUM(r.is_win)   AS wins,
           SUM(r.is_loss)  AS losses,
           SUM(r.is_draw)  AS draws,
           SUM(r.games_won) - SUM(r.games_lost) AS map_difference,
           CAST(100.0 * SUM(r.is_win) / COUNT(*) AS DECIMAL(5, 1)) AS win_rate_pct
    FROM rpt.Fact_TeamMatch r
    JOIN rpt.Dim_Team t ON t.team_key = r.team_key
    JOIN rpt.Dim_Game g ON g.game_key = r.game_key
    GROUP BY g.game_short, t.team_key, t.team_name
    HAVING COUNT(*) >= 30
), ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY game ORDER BY win_rate_pct DESC, matches DESC) AS rank_no
    FROM team_stats
)
SELECT game, rank_no, team_name, matches, wins, losses, draws, win_rate_pct, map_difference
FROM ranked
WHERE rank_no <= 5
ORDER BY game, rank_no;
GO

/* ---------- Q9. Most wins per game (top 5, any number of matches) ---------- */
WITH wins AS (
    SELECT g.game_short AS game, t.team_name, SUM(r.is_win) AS wins, COUNT(*) AS matches,
           ROW_NUMBER() OVER (PARTITION BY g.game_short ORDER BY SUM(r.is_win) DESC, COUNT(*)) AS rank_no
    FROM rpt.Fact_TeamMatch r
    JOIN rpt.Dim_Team t ON t.team_key = r.team_key
    JOIN rpt.Dim_Game g ON g.game_key = r.game_key
    GROUP BY g.game_short, t.team_key, t.team_name
)
SELECT game, rank_no, team_name, wins, matches
FROM wins
WHERE rank_no <= 5
ORDER BY game, rank_no;
GO

/* ---------- Q10. Biggest rivalries: team pairs that met most often ---------- */
WITH pairs AS (
    SELECT f.game_key,
           CASE WHEN f.team1_key < f.team2_key THEN f.team1_key ELSE f.team2_key END AS team_a,
           CASE WHEN f.team1_key < f.team2_key THEN f.team2_key ELSE f.team1_key END AS team_b,
           f.winner_team_key
    FROM dw.Fact_Match f
    WHERE f.is_completed = 1 AND f.team1_key <> -1 AND f.team2_key <> -1
)
SELECT TOP 10
       g.game_short  AS game,
       ta.team_name  AS team_a,
       tb.team_name  AS team_b,
       COUNT(*)      AS meetings,
       SUM(CASE WHEN p.winner_team_key = p.team_a THEN 1 ELSE 0 END) AS team_a_wins,
       SUM(CASE WHEN p.winner_team_key = p.team_b THEN 1 ELSE 0 END) AS team_b_wins
FROM pairs p
JOIN rpt.Dim_Game g  ON g.game_key  = p.game_key
JOIN dw.Dim_Team  ta ON ta.team_key = p.team_a
JOIN dw.Dim_Team  tb ON tb.team_key = p.team_b
GROUP BY g.game_short, p.team_a, p.team_b, ta.team_name, tb.team_name
ORDER BY meetings DESC;
GO

/* ---------- Q11. Is "team1" a neutral slot? (why Fact_TeamMatch exists) ---------- */
SELECT g.game_short AS game,
       SUM(r.is_win) + SUM(r.is_loss) AS decided_matches,
       CAST(100.0 * SUM(r.is_win) / NULLIF(SUM(r.is_win) + SUM(r.is_loss), 0) AS DECIMAL(5, 1)) AS team1_win_pct
FROM rpt.Fact_TeamMatch r
JOIN rpt.Dim_Game g ON g.game_key = r.game_key
WHERE r.side = N'team1'
GROUP BY g.game_short
ORDER BY game;
GO

/* ---------- Q12. Matches by tournament region (Dashboard 4) ---------- */
SELECT t.region,
       COUNT(*)                                              AS total_matches,
       SUM(f.is_completed)                                   AS completed,
       SUM(CASE WHEN f.status_group = N'Canceled' THEN 1 ELSE 0 END) AS canceled,
       CAST(100.0 * SUM(CASE WHEN f.status_group = N'Canceled' THEN 1 ELSE 0 END)
            / NULLIF(SUM(f.is_completed) + SUM(CASE WHEN f.status_group = N'Canceled' THEN 1 ELSE 0 END), 0)
            AS DECIMAL(5, 1))                                AS cancel_rate_pct,
       AVG(f.duration_minutes)                               AS avg_duration_min,
       COUNT(DISTINCT f.game_key)                            AS games_present
FROM rpt.Fact_Match f
JOIN rpt.Dim_Tournament t ON t.tournament_key = f.tournament_key
GROUP BY t.region
ORDER BY total_matches DESC;
GO

/* ---------- Q13. Completed matches by weekday ---------- */
SELECT d.weekday_name,
       COUNT(*) AS completed_matches,
       CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER () AS DECIMAL(5, 1)) AS share_pct
FROM rpt.Fact_Match f
JOIN rpt.Dim_Date d ON d.date_key = f.date_key
WHERE f.is_completed = 1
GROUP BY d.weekday_name, d.weekday_number
ORDER BY d.weekday_number;
GO

/* ---------- Q14. Upcoming schedule: next 15 matches ---------- */
SELECT TOP 15
       f.scheduled_at,
       g.game_short AS game,
       ISNULL(f.team1_name, N'TBD') AS team1,
       ISNULL(f.team2_name, N'TBD') AS team2,
       t.tournament_name,
       f.match_format,
       f.status_group
FROM rpt.Fact_Match f
JOIN rpt.Dim_Game       g ON g.game_key       = f.game_key
JOIN rpt.Dim_Tournament t ON t.tournament_key = f.tournament_key
WHERE f.status_group IN (N'Upcoming', N'Running')
ORDER BY f.scheduled_at;
GO

/* ---------- Q15. Data-quality summary (for the report) ---------- */
SELECT s.value  AS dq_flag,
       COUNT(*) AS matches_flagged
FROM dw.Fact_Match f
CROSS APPLY STRING_SPLIT(f.dq_flag, ';') s
WHERE f.dq_flag IS NOT NULL
GROUP BY s.value
ORDER BY matches_flagged DESC;
GO

SELECT 'Duplicate match_id'                AS check_name, COUNT(*) AS problems
FROM (SELECT match_id FROM dw.Fact_Match GROUP BY match_id HAVING COUNT(*) > 1) x
UNION ALL
SELECT 'Winner is not one of the two teams', COUNT(*)
FROM dw.Fact_Match
WHERE winner_team_key IS NOT NULL AND winner_team_key NOT IN (team1_key, team2_key)
UNION ALL
SELECT 'Canceled match with a score', COUNT(*)
FROM dw.Fact_Match
WHERE [status] = 'canceled' AND (team1_score IS NOT NULL OR team2_score IS NOT NULL);
GO
