#!/bin/bash
# Roda todas as migrações e os testes de segurança num Postgres local
# descartável (nunca no Supabase de verdade).
#
# Uso: PGHOST=/tmp PGPORT=5432 PGUSER=postgres supabase/tests/run_tests.sh
# Cria e apaga um banco chamado spendle_test.
set -euo pipefail
cd "$(dirname "$0")/../.."
DB=spendle_test
P="psql -v ON_ERROR_STOP=1 -q -X"
$P -d postgres -c "drop database if exists $DB" -c "create database $DB"
$P -d $DB -f supabase/tests/supabase_stub.sql >/dev/null 2>&1
for f in supabase/migrations/*.sql; do
  $P -d $DB -f "$f" >/dev/null 2>&1 || { echo "falhou: $f"; $P -d $DB -f "$f"; exit 1; }
done
for t in supabase/tests/*_test.sql; do
  echo "== $t"
  $P -d $DB -f "$t"
done
$P -d postgres -c "drop database $DB"
echo "Tudo certo."
