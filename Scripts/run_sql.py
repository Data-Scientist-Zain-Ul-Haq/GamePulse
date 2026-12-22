# run_sql.py
# Sends our .sql files to SQL Server and prints the results.
# The real warehouse work is inside the .sql files; this script just runs them.
#
#   python Scripts\run_sql.py                         -> runs 02, 03, 04 and 05
#   python Scripts\run_sql.py 06_analysis_queries.sql -> runs one file
#
# SQL Server tools (like SSMS) split a script into parts at every line that
# says GO. pyodbc does not understand GO, so we split the file ourselves.

import re
import sys
from pathlib import Path

sys.path.append(str(Path(__file__).parent.parent))  # so we can import config.py
import config

DEFAULT_FILES = ["02_create_warehouse.sql", "03_load_warehouse.sql",
                 "04_validate_warehouse.sql", "05_reporting_views.sql"]


def print_result(cursor):
    """Print the rows of a SELECT as a simple table."""
    columns = [column[0] for column in cursor.description]
    rows = [["NULL" if value is None else str(value) for value in row] for row in cursor.fetchall()]
    widths = [max([len(columns[i])] + [len(row[i]) for row in rows]) for i in range(len(columns))]

    print("   " + "  ".join(columns[i].ljust(widths[i]) for i in range(len(columns))))
    print("   " + "  ".join("-" * width for width in widths))
    for row in rows:
        print("   " + "  ".join(row[i].ljust(widths[i]) for i in range(len(columns))))
    print()


def run_file(connection, sql_file):
    print("=" * 60)
    print("RUNNING:", sql_file.name)
    print("=" * 60)

    text = sql_file.read_text(encoding="utf-8")
    parts = re.split(r"^\s*GO\s*$", text, flags=re.MULTILINE | re.IGNORECASE)

    cursor = connection.cursor()
    for part in parts:
        if part.strip() == "":
            continue
        try:
            cursor.execute(part)
            # one part can return several result tables
            while True:
                if cursor.description:
                    print_result(cursor)
                if not cursor.nextset():
                    break
        except Exception as error:
            print("ERROR in", sql_file.name, ":", error)
            print("The part that failed starts with:\n", part.strip()[:300])
            sys.exit(1)

    print(sql_file.name, "finished OK\n")


if __name__ == "__main__":
    files = sys.argv[1:] if len(sys.argv) > 1 else DEFAULT_FILES
    connection = config.connect_to_sql(autocommit=True)
    for name in files:
        run_file(connection, config.SQL_DIR / name)
    connection.close()
