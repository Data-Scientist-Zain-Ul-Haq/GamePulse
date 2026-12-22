# config.py
# Settings shared by all scripts. The values are read from the .env file,
# so the API token and database name are not written inside the code.

import os
from pathlib import Path

from dotenv import load_dotenv

PROJECT_FOLDER = Path(__file__).parent
load_dotenv(PROJECT_FOLDER / ".env")

# PandaScore API
PANDASCORE_TOKEN = os.getenv("PANDASCORE_TOKEN")
API_URL = os.getenv("PANDASCORE_BASE_URL", "https://api.pandascore.co")
WAIT_BETWEEN_REQUESTS = float(os.getenv("REQUEST_DELAY", "1"))  # seconds

# first date kept in the warehouse (the window is START_DATE -> today)
START_DATE = os.getenv("START_DATE", "2025-01-01")

# our short name for each game -> the name PandaScore uses in its URLs
GAMES = {"cs2": "csgo", "valorant": "valorant", "dota2": "dota2", "lol": "lol"}

# folders
PAST_DIR = PROJECT_FOLDER / "Data" / "Raw" / "past"          # past matches, one file per page
UPCOMING_DIR = PROJECT_FOLDER / "Data" / "Raw" / "upcoming"  # upcoming + running matches
CLEAN_DIR = PROJECT_FOLDER / "Data" / "Clean"                # clean CSV tables
SQL_DIR = PROJECT_FOLDER / "sql scripts"

# SQL Server (Windows Authentication)
SQL_SERVER = os.getenv("SQL_SERVER", r"ZAINPC\SQLEXPRESS")
SQL_DATABASE = os.getenv("SQL_DATABASE", "GamePulse")


def connect_to_sql(database=SQL_DATABASE, autocommit=False):
    """Open a connection to SQL Server using the ODBC driver."""
    import pyodbc

    connection_string = (
        "DRIVER={ODBC Driver 17 for SQL Server};"
        f"SERVER={SQL_SERVER};DATABASE={database};"
        "Trusted_Connection=yes;TrustServerCertificate=yes;"
    )
    # use Driver 18 if it is installed (newer computers have 18 instead of 17)
    if "ODBC Driver 18 for SQL Server" in pyodbc.drivers():
        connection_string = connection_string.replace("Driver 17", "Driver 18")
    return pyodbc.connect(connection_string, autocommit=autocommit)
