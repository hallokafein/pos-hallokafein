#!/usr/bin/env bash
set -Eeuo pipefail

# Usage: write_pg_service "$connection_url" service_name
# PGSERVICEFILE must point at a private temporary file (umask 077).
write_pg_service() {
  local connection_url="$1"
  local service_name="$2"
  PG_CONNECTION_URL="$connection_url" PG_SERVICE_NAME="$service_name" python3 - "$PGSERVICEFILE" <<'PY'
import os
import sys
from urllib.parse import parse_qs, unquote, urlsplit

url = urlsplit(os.environ["PG_CONNECTION_URL"])
if url.scheme not in {"postgres", "postgresql"} or not url.hostname or not url.path.strip("/"):
    raise SystemExit("Expected a PostgreSQL connection URL with a host and database")
query = parse_qs(url.query, keep_blank_values=False)
fields = {
    "host": url.hostname,
    "port": str(url.port or 5432),
    "dbname": unquote(url.path.lstrip("/")),
    "user": unquote(url.username or ""),
    "password": unquote(url.password or ""),
}
for key in ("sslmode", "sslrootcert", "sslcert", "sslkey", "connect_timeout", "application_name"):
    if key in query:
        fields[key] = query[key][-1]
if "schema" in query:
    fields["options"] = "-c search_path=" + query["schema"][-1]
if not fields["user"]:
    raise SystemExit("PostgreSQL URL must include a username")
with open(sys.argv[1], "a", encoding="utf-8") as service_file:
    service_file.write("[" + os.environ["PG_SERVICE_NAME"] + "]\n")
    for key, value in fields.items():
        escaped = value.replace("\\", "\\\\").replace("'", "\\'")
        service_file.write(key + "=" + escaped + "\n")
PY
}
