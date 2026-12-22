USE GamePulse;
GO

IF SCHEMA_ID(N'dw') IS NULL
    EXEC (N'CREATE SCHEMA dw');
GO

DROP TABLE IF EXISTS dw.Fact_TeamMatch;
DROP TABLE IF EXISTS dw.Fact_MatchGame;
DROP TABLE IF EXISTS dw.Fact_Match;
DROP TABLE IF EXISTS dw.Dim_Team;
DROP TABLE IF EXISTS dw.Dim_Tournament;
DROP TABLE IF EXISTS dw.Dim_Series;
DROP TABLE IF EXISTS dw.Dim_League;
DROP TABLE IF EXISTS dw.Dim_Game;
DROP TABLE IF EXISTS dw.Dim_Date;
GO

/* ---------------- DIMENSIONS ---------------- */

CREATE TABLE dw.Dim_Game (
    game_key   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Dim_Game PRIMARY KEY,
    game_id    INT           NOT NULL CONSTRAINT UQ_Dim_Game_id UNIQUE,
    game_name  NVARCHAR(200) NOT NULL,
    game_slug  NVARCHAR(200) NULL
);

CREATE TABLE dw.Dim_League (
    league_key   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Dim_League PRIMARY KEY,
    league_id    INT            NOT NULL CONSTRAINT UQ_Dim_League_id UNIQUE,
    league_name  NVARCHAR(500)  NULL,
    league_slug  NVARCHAR(500)  NULL,
    league_url   NVARCHAR(1000) NULL
);

CREATE TABLE dw.Dim_Series (
    series_key        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Dim_Series PRIMARY KEY,
    series_id         INT           NOT NULL CONSTRAINT UQ_Dim_Series_id UNIQUE,
    series_name       NVARCHAR(500) NULL,
    series_full_name  NVARCHAR(500) NULL,
    series_year       INT           NULL,
    series_season     NVARCHAR(200) NULL,
    series_begin_at   DATETIME2(0)  NULL,
    series_end_at     DATETIME2(0)  NULL
);

CREATE TABLE dw.Dim_Tournament (
    tournament_key       INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Dim_Tournament PRIMARY KEY,
    tournament_id        INT           NOT NULL CONSTRAINT UQ_Dim_Tournament_id UNIQUE,
    tournament_name      NVARCHAR(500) NULL,
    tournament_type      NVARCHAR(200) NULL,
    country              NVARCHAR(100) NOT NULL,
    region               NVARCHAR(100) NOT NULL,
    tier                 NVARCHAR(100) NULL,
    prizepool            NVARCHAR(500) NULL,
    has_bracket          BIT           NULL,
    tournament_begin_at  DATETIME2(0)  NULL,
    tournament_end_at    DATETIME2(0)  NULL
);

CREATE TABLE dw.Dim_Team (
    team_key    INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Dim_Team PRIMARY KEY,
    team_id     INT           NOT NULL CONSTRAINT UQ_Dim_Team_id UNIQUE,
    team_name   NVARCHAR(500) NOT NULL,
    acronym     NVARCHAR(200) NULL,
    team_slug   NVARCHAR(500) NULL,
    location    NVARCHAR(100) NOT NULL,
    game_key    INT           NULL CONSTRAINT FK_Dim_Team_Game REFERENCES dw.Dim_Game (game_key)
);

CREATE TABLE dw.Dim_Date (
    date_key         INT          NOT NULL CONSTRAINT PK_Dim_Date PRIMARY KEY,   -- yyyymmdd, -1 = unknown
    full_date        DATE         NULL,
    calendar_year    INT          NULL,
    calendar_quarter INT          NULL,
    calendar_month   INT          NULL,
    month_name       NVARCHAR(30) NOT NULL,
    day_of_month     INT          NULL,
    weekday_name     NVARCHAR(30) NOT NULL,
    is_weekend       BIT          NULL
);

/* ---------------- FACTS ---------------- */

CREATE TABLE dw.Fact_Match (
    match_key        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Fact_Match PRIMARY KEY,
    match_id         INT           NOT NULL CONSTRAINT UQ_Fact_Match_id UNIQUE,   -- source id (degenerate dimension)
    game_key         INT           NOT NULL CONSTRAINT FK_FM_Game       REFERENCES dw.Dim_Game (game_key),
    league_key       INT           NOT NULL CONSTRAINT FK_FM_League     REFERENCES dw.Dim_League (league_key),
    series_key       INT           NOT NULL CONSTRAINT FK_FM_Series     REFERENCES dw.Dim_Series (series_key),
    tournament_key   INT           NOT NULL CONSTRAINT FK_FM_Tournament REFERENCES dw.Dim_Tournament (tournament_key),
    date_key         INT           NOT NULL CONSTRAINT FK_FM_Date       REFERENCES dw.Dim_Date (date_key),
    team1_key        INT           NOT NULL CONSTRAINT FK_FM_Team1      REFERENCES dw.Dim_Team (team_key),
    team2_key        INT           NOT NULL CONSTRAINT FK_FM_Team2      REFERENCES dw.Dim_Team (team_key),
    winner_team_key  INT           NULL     CONSTRAINT FK_FM_Winner     REFERENCES dw.Dim_Team (team_key),  -- NULL = draw / not completed
    match_name       NVARCHAR(1000) NULL,
    [status]         NVARCHAR(100) NOT NULL,
    match_type       NVARCHAR(100) NULL,
    number_of_games  INT           NULL,
    scheduled_at     DATETIME2(0)  NULL,
    begin_at         DATETIME2(0)  NULL,
    end_at           DATETIME2(0)  NULL,
    team1_score      INT           NULL,      -- NULL unless the match was completed with a valid score
    team2_score      INT           NULL,
    duration_minutes INT           NULL,      -- NULL when times are missing or implausible (> 24 h)
    is_completed     BIT           NOT NULL,
    is_draw          BIT           NOT NULL,
    is_forfeit       BIT           NOT NULL,
    is_rescheduled   BIT           NOT NULL,
    dq_flag          NVARCHAR(500) NULL
);

CREATE TABLE dw.Fact_MatchGame (
    match_game_key   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Fact_MatchGame PRIMARY KEY,
    game_match_id    INT           NOT NULL CONSTRAINT UQ_Fact_MatchGame_id UNIQUE,  -- source id of the individual game
    match_key        INT           NOT NULL CONSTRAINT FK_FMG_Match  REFERENCES dw.Fact_Match (match_key),
    game_key         INT           NOT NULL CONSTRAINT FK_FMG_Game   REFERENCES dw.Dim_Game (game_key),
    date_key         INT           NOT NULL CONSTRAINT FK_FMG_Date   REFERENCES dw.Dim_Date (date_key),
    winner_team_key  INT           NULL     CONSTRAINT FK_FMG_Winner REFERENCES dw.Dim_Team (team_key),
    position         INT           NULL,      -- game number inside the match (1, 2, 3 ...)
    [status]         NVARCHAR(100) NOT NULL,
    length_seconds   INT           NULL,      -- NULL when missing or implausible (<= 0 or > 4 h)
    begin_at         DATETIME2(0)  NULL,
    end_at           DATETIME2(0)  NULL,
    is_finished      BIT           NOT NULL,
    is_forfeit       BIT           NOT NULL,
    dq_flag          NVARCHAR(500) NULL
);

/* One row per TEAM per completed match (2 rows per match).
   Needed because team1/team2 are not neutral: team1 wins 53-56% of matches,
   so wins and win rates must be computed per team, not per team1 slot. */
CREATE TABLE dw.Fact_TeamMatch (
    team_match_key     INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Fact_TeamMatch PRIMARY KEY,
    match_key          INT          NOT NULL CONSTRAINT FK_FTM_Match      REFERENCES dw.Fact_Match (match_key),
    team_key           INT          NOT NULL CONSTRAINT FK_FTM_Team       REFERENCES dw.Dim_Team (team_key),
    opponent_team_key  INT          NOT NULL CONSTRAINT FK_FTM_Opponent   REFERENCES dw.Dim_Team (team_key),
    game_key           INT          NOT NULL CONSTRAINT FK_FTM_Game       REFERENCES dw.Dim_Game (game_key),
    date_key           INT          NOT NULL CONSTRAINT FK_FTM_Date       REFERENCES dw.Dim_Date (date_key),
    tournament_key     INT          NOT NULL CONSTRAINT FK_FTM_Tournament REFERENCES dw.Dim_Tournament (tournament_key),
    side               NVARCHAR(5)  NOT NULL,      -- 'team1' or 'team2' (slot in the source match)
    is_win             BIT          NOT NULL,
    is_loss            BIT          NOT NULL,
    is_draw            BIT          NOT NULL,
    is_forfeit         BIT          NOT NULL,
    games_won          INT          NULL,          -- this team's score
    games_lost         INT          NULL,          -- opponent's score
    CONSTRAINT UQ_FTM_Match_Team UNIQUE (match_key, team_key)
);

/* ---------------- INDEXES ON FOREIGN KEYS ---------------- */
CREATE INDEX IX_FM_Game       ON dw.Fact_Match (game_key);
CREATE INDEX IX_FM_Date       ON dw.Fact_Match (date_key);
CREATE INDEX IX_FM_Tournament ON dw.Fact_Match (tournament_key);
CREATE INDEX IX_FM_Team1      ON dw.Fact_Match (team1_key);
CREATE INDEX IX_FM_Team2      ON dw.Fact_Match (team2_key);
CREATE INDEX IX_FM_Winner     ON dw.Fact_Match (winner_team_key);
CREATE INDEX IX_FMG_Match     ON dw.Fact_MatchGame (match_key);
CREATE INDEX IX_FMG_Game      ON dw.Fact_MatchGame (game_key);
CREATE INDEX IX_FTM_Team      ON dw.Fact_TeamMatch (team_key);
CREATE INDEX IX_FTM_Game      ON dw.Fact_TeamMatch (game_key);
CREATE INDEX IX_FTM_Date      ON dw.Fact_TeamMatch (date_key);
GO
