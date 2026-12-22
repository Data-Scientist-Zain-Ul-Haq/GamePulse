# load_staging.py
# Step 4: copy the clean CSV files into the staging tables in SQL Server.
#   1. create the database if it does not exist yet
#   2. run 01_create_staging.sql (creates empty stg tables)
#   3. insert every CSV into its stg table
#   4. check that SQL Server has the same number of rows as each CSV

import sys
from pathlib import Path

import pandas as pd

sys.path.append(str(Path(__file__).parent.parent))  # so we can import config.py
import config
from run_sql import run_file

TABLES = ["dim_game", "dim_league", "dim_series", "dim_tournament",
          "dim_team", "dim_date", "fact_match", "fact_match_game"]


def clean_value(value):
    """pyodbc cannot insert pandas NaN or numpy numbers, so change them to plain Python values."""
    if pd.isna(value):
        return None
    if hasattr(value, "item"):  # numpy number -> Python number
        value = value.item()
    if isinstance(value, float) and value.is_integer():
        return int(value)
    return value


# 1. create the database
master = config.connect_to_sql(database="master", autocommit=True)
master.cursor().execute(
    f"IF DB_ID('{config.SQL_DATABASE}') IS NULL CREATE DATABASE [{config.SQL_DATABASE}]")
master.close()

# 2. create the staging tables
connection = config.connect_to_sql(autocommit=True)
run_file(connection, config.SQL_DIR / "01_create_staging.sql")
connection.close()

# 3. load every CSV
connection = config.connect_to_sql()
cursor = connection.cursor()
cursor.fast_executemany = True  # sends the rows in batches (much faster)

csv_rows = {}
for table in TABLES:
    df = pd.read_csv(config.CLEAN_DIR / f"{table}.csv", encoding="utf-8-sig")
    columns = ", ".join(f"[{c}]" for c in df.columns)
    placeholders = ", ".join("?" for _ in df.columns)
    rows = [[clean_value(v) for v in row] for row in df.itertuples(index=False)]

    cursor.executemany(f"INSERT INTO stg.{table} ({columns}) VALUES ({placeholders})", rows)
    connection.commit()
    csv_rows[table] = len(df)
    print(f"stg.{table:<18} {len(df):>7} rows loaded")

# 4. compare row counts
print("\nCheck: CSV rows vs SQL Server rows")
for table in TABLES:
    sql_rows = cursor.execute(f"SELECT COUNT(*) FROM stg.{table}").fetchone()[0]
    result = "OK" if sql_rows == csv_rows[table] else "MISMATCH"
    print(f"  {table:<18} csv={csv_rows[table]:>7}  sql={sql_rows:>7}  {result}")

connection.close()
