#!/bin/sh
# Applies schema.sql + v5 + v6 (twice) to a throwaway local PostgreSQL with
# Supabase-like stubs, then runs the RLS/scheduler checks. Never touches Supabase.
# Needs PostgreSQL 15+ binaries (PG_BIN) and permission to run them.
set -e
cd "$(dirname "$0")/../.."
PG_BIN=${PG_BIN:-/usr/lib/postgresql/16/bin}; D=$(mktemp -d); PORT=${PORT:-5499}
"$PG_BIN/initdb" -D "$D/data" -A trust -U postgres >/dev/null
"$PG_BIN/pg_ctl" -D "$D/data" -o "-k $D -p $PORT -c listen_addresses=" -l "$D/log" -w start >/dev/null
trap '"$PG_BIN/pg_ctl" -D "$D/data" stop -m fast >/dev/null; rm -rf "$D"' EXIT
psql -h "$D" -p $PORT -U postgres -q -c "create database panda"
Q="psql -h $D -p $PORT -U postgres -d panda -v ON_ERROR_STOP=1 -q -o /dev/null"
$Q -f database/tests/supabase_stubs.sql 2>/dev/null
$Q -f database/schema.sql
$Q -f database/v5_queue.sql
$Q -c "insert into profiles values ('11111111-1111-4111-8111-111111111111','Mim','PANDA_01'),('22222222-2222-4222-8222-222222222222','Ashraful','PANDA_02');
 update devices set queue_enabled=true where id='PANDA_02';
 insert into messages(sender_device,recipient_device,payload) values ('PANDA_01','PANDA_02','LOVE'),('PANDA_02','PANDA_01','TEXT:hello');"
BEFORE=$(psql -h "$D" -p $PORT -U postgres -d panda -tAc "select count(*) from messages")
$Q -f database/v6_upgrade.sql 2>/dev/null; $Q -f database/v6_upgrade.sql 2>/dev/null
AFTER=$(psql -h "$D" -p $PORT -U postgres -d panda -tAc "select count(*) from messages")
[ "$BEFORE" = "$AFTER" ] && echo "ok - v6 migration applied twice, $AFTER messages preserved" || { echo "FAIL - message count changed"; exit 1; }
# v8: clock default switches stored "face" once; a later explicit "face" survives a re-run.
$Q -c "update device_settings set settings='{\"idle\":\"face\",\"face\":\"shy\"}' where device_id='PANDA_01'"
$Q -f database/v8_display.sql
V8A=$(psql -h "$D" -p $PORT -U postgres -d panda -tAc "select string_agg(device_id||'='||(settings->>'idle')||'/'||coalesce(settings->>'face','-'), ',' order by device_id) from device_settings")
$Q -c "update device_settings set settings=jsonb_set(settings,'{idle}','\"face\"') where device_id='PANDA_02'"
$Q -f database/v8_display.sql
V8B=$(psql -h "$D" -p $PORT -U postgres -d panda -tAc "select settings->>'idle' from device_settings where device_id='PANDA_02'")
AFTER8=$(psql -h "$D" -p $PORT -U postgres -d panda -tAc "select count(*) from messages")
[ "$V8A" = "PANDA_01=clock/shy,PANDA_02=clock/-" ] && [ "$V8B" = "face" ] && [ "$AFTER8" = "$AFTER" ] \
  && echo "ok - v8 clock default applied once, other settings and $AFTER8 messages kept" \
  || { echo "FAIL - v8 migration: $V8A / $V8B / $AFTER8"; exit 1; }
psql -h "$D" -p $PORT -U postgres -d panda -tA -f database/tests/rls_test.sql 2>&1 | sed 's/^/   /'
