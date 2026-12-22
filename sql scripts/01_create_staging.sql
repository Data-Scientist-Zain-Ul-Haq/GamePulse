USE GamePulse;
GO

IF SCHEMA_ID(N'stg') IS NULL
    EXEC (N'CREATE SCHEMA stg');
GO

DROP TABLE IF EXISTS stg.fact_match_game;
DROP TABLE IF EXISTS stg.fact_match;
DROP TABLE IF EXISTS stg.dim_team;
DROP TABLE IF EXISTS stg.dim_tournament;
DROP TABLE IF EXISTS stg.dim_series;
DROP TABLE IF EXISTS stg.dim_league;
DROP TABLE IF EXISTS stg.dim_game;
DROP TABLE IF EXISTS stg.dim_date;
GO

CREATE TABLE stg.dim_game (
    game_id        INT            NULL,
    game_name      NVARCHAR(200)  NULL,
    game_slug      NVARCHAR(200)  NULL
);

CREATE TABLE stg.dim_league (
    league_id      INT            NULL,
    league_name    NVARCHAR(500)  NULL,
    league_slug    NVARCHAR(500)  NULL,
    league_url     NVARCHAR(1000) NULL
);

CREATE TABLE stg.dim_series (
    series_id         INT            NULL,
    league_id         INT            NULL,
    series_name       NVARCHAR(500)  NULL,
    series_full_name  NVARCHAR(500)  NULL,
    series_year       INT            NULL,
    series_season     NVARCHAR(200)  NULL,
    series_begin_at   DATETIME2(0)   NULL,
    series_end_at     DATETIME2(0)   NULL
);

CREATE TABLE stg.dim_tournament (
    tournament_id        INT            NULL,
    series_id            INT            NULL,
    league_id            INT            NULL,
    tournament_name      NVARCHAR(500)  NULL,
    tournament_type      NVARCHAR(200)  NULL,
    country              NVARCHAR(100)  NULL,
    region               NVARCHAR(100)  NULL,
    tier                 NVARCHAR(100)  NULL,
    prizepool            NVARCHAR(500)  NULL,
    has_bracket          BIT            NULL,
    tournament_begin_at  DATETIME2(0)   NULL,
    tournament_end_at    DATETIME2(0)   NULL
);

CREATE TABLE stg.dim_team (
    team_id           INT            NULL,
    team_name         NVARCHAR(500)  NULL,
    acronym           NVARCHAR(200)  NULL,
    team_slug         NVARCHAR(500)  NULL,
    location          NVARCHAR(100)  NULL,
    game_id           INT            NULL,
    appears_in_games  INT            NULL
);

CREATE TABLE stg.dim_date (
    date_key      INT           NULL,
    full_date     DATE          NULL,
    [year]        INT           NULL,
    [quarter]     INT           NULL,
    [month]       INT           NULL,
    month_name    NVARCHAR(30)  NULL,
    [day]         INT           NULL,
    weekday_name  NVARCHAR(30)  NULL,
    is_weekend    BIT           NULL
);

CREATE TABLE stg.fact_match (
    match_id         INT            NULL,
    game_id          INT            NULL,
    league_id        INT            NULL,
    series_id        INT            NULL,
    tournament_id    INT            NULL,
    date_key         INT            NULL,
    match_name       NVARCHAR(1000) NULL,
    [status]         NVARCHAR(100)  NULL,
    match_type       NVARCHAR(100)  NULL,
    number_of_games  INT            NULL,
    scheduled_at     DATETIME2(0)   NULL,
    begin_at         DATETIME2(0)   NULL,
    end_at           DATETIME2(0)   NULL,
    team1_id         INT            NULL,
    team2_id         INT            NULL,
    team1_score      INT            NULL,
    team2_score      INT            NULL,
    winner_team_id   INT            NULL,
    is_completed     BIT            NULL,
    is_draw          BIT            NULL,
    is_forfeit       BIT            NULL,
    is_rescheduled   BIT            NULL,
    dq_flag          NVARCHAR(500)  NULL
);

CREATE TABLE stg.fact_match_game (
    game_match_id   INT            NULL,
    match_id        INT            NULL,
    game_id         INT            NULL,
    position        INT            NULL,
    [status]        NVARCHAR(100)  NULL,
    length_seconds  INT            NULL,
    begin_at        DATETIME2(0)   NULL,
    end_at          DATETIME2(0)   NULL,
    winner_team_id  INT            NULL,
    is_finished     BIT            NULL,
    is_forfeit      BIT            NULL,
    dq_flag         NVARCHAR(500)  NULL
);
GO
