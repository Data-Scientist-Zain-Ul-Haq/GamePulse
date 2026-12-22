USE GamePulse;
GO

/* ---------- E1. Top 5 teams per game in S and A tier (min 20 such matches) ---------- */
WITH elite AS (
    SELECT g.game_short AS game,
           t.team_key,
           t.team_name,
           COUNT(*)       AS sa_matches,
           SUM(r.is_win)  AS wins,
           SUM(r.is_loss) AS losses,
           SUM(r.is_draw) AS draws,
           SUM(r.games_won) - SUM(r.games_lost) AS map_difference,
           CAST(100.0 * SUM(r.is_win) / COUNT(*) AS DECIMAL(5, 1)) AS win_rate_pct
    FROM rpt.Fact_TeamMatch r
    JOIN rpt.Dim_Team       t  ON t.team_key        = r.team_key
    JOIN rpt.Dim_Game       g  ON g.game_key        = r.game_key
    JOIN rpt.Dim_Tournament tr ON tr.tournament_key = r.tournament_key
    WHERE tr.tier IN (N'S', N'A')
    GROUP BY g.game_short, t.team_key, t.team_name
    HAVING COUNT(*) >= 20
), ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY game ORDER BY win_rate_pct DESC, sa_matches DESC) AS rank_no
    FROM elite
)
SELECT game, rank_no, team_name, sa_matches, wins, losses, draws, win_rate_pct, map_difference
FROM ranked
WHERE rank_no <= 5
ORDER BY game, rank_no;
GO

/* ---------- E2. Best S/A-tier team per game in each year (min 10 such matches) ---------- */
WITH yearly AS (
    SELECT g.game_short     AS game,
           d.calendar_year  AS [year],
           t.team_name,
           COUNT(*)         AS sa_matches,
           CAST(100.0 * SUM(r.is_win) / COUNT(*) AS DECIMAL(5, 1)) AS win_rate_pct,
           ROW_NUMBER() OVER (PARTITION BY g.game_short, d.calendar_year
                              ORDER BY 1.0 * SUM(r.is_win) / COUNT(*) DESC, COUNT(*) DESC) AS rank_no
    FROM rpt.Fact_TeamMatch r
    JOIN rpt.Dim_Team       t  ON t.team_key        = r.team_key
    JOIN rpt.Dim_Game       g  ON g.game_key        = r.game_key
    JOIN rpt.Dim_Date       d  ON d.date_key        = r.date_key
    JOIN rpt.Dim_Tournament tr ON tr.tournament_key = r.tournament_key
    WHERE tr.tier IN (N'S', N'A')
    GROUP BY g.game_short, d.calendar_year, t.team_key, t.team_name
    HAVING COUNT(*) >= 10
)
SELECT game, [year], team_name, sa_matches, win_rate_pct
FROM yearly
WHERE rank_no = 1
ORDER BY game, [year];
GO
