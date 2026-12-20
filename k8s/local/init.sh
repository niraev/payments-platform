#!/bin/sh
# One database and one user per service, so no service can read another's tables.
set -eu
for name in installments ledger; do
  psql -v ON_ERROR_STOP=1 -U postgres <<SQL
CREATE USER $name PASSWORD 'local';
CREATE DATABASE $name OWNER $name;
REVOKE CONNECT ON DATABASE $name FROM PUBLIC;
SQL
done
