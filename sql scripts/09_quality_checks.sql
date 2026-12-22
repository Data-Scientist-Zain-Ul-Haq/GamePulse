USE GamePulse;
GO

/* ---------- C1. Are forfeits completed or canceled matches? ----------
   Result: every forfeit is a canceled match, so forfeits are a reason
   for cancellation, not a match result. */
SELECT [status], is_forfeit, COUNT(*) AS matches
FROM dw.Fact_Match
WHERE is_forfeit = 1
GROUP BY [status], is_forfeit;
GO

/* ---------- C2. Status groups used by the dashboard ---------- */
SELECT status_group, COUNT(*) AS matches
FROM rpt.Fact_Match
GROUP BY status_group
ORDER BY matches DESC;
GO

/* ---------- C3. Data-quality flag combinations (Data Quality page) ---------- */
SELECT ISNULL(dq_flag, N'(no flag)') AS dq_flag, COUNT(*) AS matches
FROM rpt.Fact_Match
GROUP BY dq_flag
ORDER BY matches DESC;
GO

/* ---------- C4. Every tournament has a full name (league - series - stage) ---------- */
SELECT COUNT(*) AS tournaments,
       SUM(CASE WHEN tournament_full_name IS NULL OR tournament_full_name = N'' THEN 1 ELSE 0 END) AS missing_full_name
FROM rpt.Dim_Tournament;
GO
