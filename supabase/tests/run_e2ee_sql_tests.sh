#!/usr/bin/env bash
# Runs the E2EE migrations and checks their access rules on a throwaway local
# Postgres (nothing touches Supabase). Needs a Postgres install; set PGBIN if
# it is not Postgres.app. Usage: supabase/tests/run_e2ee_sql_tests.sh
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
PGBIN="${PGBIN:-/Applications/Postgres.app/Contents/Versions/18/bin}"
WORK="$(mktemp -d)"
export PGSOCK="$WORK" PGBIN REPO
trap '"$PGBIN/pg_ctl" -D "$WORK/data" -m immediate stop >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT
"$PGBIN/initdb" -D "$WORK/data" -U postgres --auth=trust -E UTF8 >/dev/null
"$PGBIN/pg_ctl" -D "$WORK/data" -o "-p 54329 -k $WORK -c listen_addresses=''" -l "$WORK/pg.log" -w start >/dev/null
P() { "$PGBIN/psql" -h "$WORK" -p 54329 -U postgres -v ON_ERROR_STOP=1 -q "$@"; }
P -f "$REPO/supabase/tests/e2ee_stub.sql"
# helper functions come from the real RLS migration
python3 - "$REPO" "$WORK" <<'PY'
import re,sys
repo,work=sys.argv[1:3]
rls=open(repo+'/supabase/migrations/20261031000000_secure_rls.sql').read()
out=''
for n in ['is_group_member','is_group_admin','shares_group_with']:
    out+=re.search(r'create or replace function public\.%s\(.*?\$\$;'%n,rls,re.S).group(0)+'\n'
open(work+'/fns.sql','w').write(out)
PY
P -f "$WORK/fns.sql"
P -f "$REPO/supabase/migrations/20261212000000_e2ee.sql" 2>/dev/null
P -f "$REPO/supabase/migrations/20261212010000_e2ee_guards.sql" 2>/dev/null
P -f "$REPO/supabase/tests/e2ee_stub_post.sql"
python3 "$REPO/supabase/tests/e2ee_sql_test.py"
