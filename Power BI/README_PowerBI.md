# GamePulse – Power BI (Phase 6)

**Open `GamePulse.pbix`.** It connects to SQL Server `ZAINPC\SQLEXPRESS`, database `GamePulse`,
and imports only the reporting views (`rpt` schema, made by `sql scripts\05_reporting_views.sql`).

To load fresh data after re-running the pipeline: **Home → Refresh**.

## Files in this folder
| File | What it is |
|---|---|
| `GamePulse.pbix` | The finished report (8 pages, 71 DAX measures, 3 hierarchies, light GamePulse theme with navigation sidebar) |
| `GamePulse.pbip` + `GamePulse.Report\` + `GamePulse.SemanticModel\` | The same report saved as a Power BI *project* (text files: model.bim, report.json). Useful to show the model as code. |
| `GamePulse_measures.dax` | All DAX measures, for documentation / viva |
| `GamePulse_theme.json` | The colour theme (View → Themes → Browse for themes) |

## Model
Also imported: the data marts `mart_competition.Fact_MatchSummary` (Mart_MatchSummary) and
`mart_team.Fact_TeamMonthly` / `Fact_HeadToHead` (Mart_TeamMonthly, Mart_HeadToHead), linked to the same
conformed dimensions. 28 relationships, all many-to-one, single direction, active.
Hierarchies: Calendar (Year > Quarter > Month > Day), Competition (Tier > League > Series > Tournament),
Geography (Region > Country).

Star schema (fact constellation): `Fact_Match`, `Fact_TeamMatch`, `Fact_MatchGame` share the
dimensions `Dim_Game`, `Dim_Date`, `Dim_Tournament`, `Dim_League`, `Dim_Series`.
`Fact_TeamMatch` also links to `Dim_Team` and `Dim_Opponent` (head-to-head).
All relationships are many-to-one, single direction. `Dim_Date` is marked as the date table.

## Pages
1. **Overview** – KPI cards, completed matches per month by game, status mix, cancellations (forfeit vs other), match duration.
2. **Competition** – leagues/series/tournaments, maps per match, tier mix, best-of format mix, biggest tournaments, busiest leagues.
3. **Team performance** – leaderboard (30+ matches), most wins, head-to-head (team vs opponent), first-listed-team bias.
   Set TIER = S + A for the elite ranking.
4. **Time & Region** – 2026 vs 2025 (same dates), seasonality, weekday pattern, regions and region quality.
5. **Upcoming** – schedule snapshot of 15 Dec 2026, upcoming by game and tier, overdue matches.
6. **Data quality** – clean vs flagged rows, each data-quality flag, flagged share by game, cleaning rules.

The left sidebar has page buttons (Ctrl+click in Power BI Desktop, normal click in reading view) and the
Game, Year and Tournament tier slicers, which are synced across all pages.

7. **OLAP: competition** (mart_competition) – roll-up / drill-down chart Year > Quarter > Month, decomposition tree,
   pivot matrix Tier > League > Series > Tournament x Game with '% of parent'.
8. **OLAP: teams** (mart_team) – dice by tier, pivot Game > Team x Year > Quarter, volume vs win-rate scatter,
   head-to-head rivalries.

OLAP operations in Power BI: roll-up / drill-down (drill arrows, matrix +/-), slice (Year), dice (Game + Year + Tier
together), pivot (matrix columns), drill-through (right-click a value > Show as table), drill-across (marts share
the same dimensions). The same operations in SQL: `sql scripts\11_olap_operations.sql`.

## Key findings shown
- 55,750 matches; CS2 is 58% of all matches, mostly D-tier online leagues.
- 6.3% of matches were canceled; 84.5% of cancellations were forfeits (all forfeits are canceled matches).
- The team listed first by the source wins 53–56% of decided matches in every game (why Fact_TeamMatch exists).
- Completed matches in 2026 are +1.1% vs the same dates in 2025; June and December are the quietest months.
- Elite (S/A) leaders: Vitality (CS2), Gen.G (LoL), PARIVISION (Dota 2), Paper Rex (Valorant).
