#!/bin/bash
# Lokal sinov bazasi: Supabase stub (auth, extensions, net, vault, cron, storage) + barcha migratsiyalar.
# Postgres 15+ (PGHOST/PGPORT kerak bo'lsa o'zgartiring). Baza nomi: t
# Reset test DB and apply stubs + all migrations. Usage: reset.sh [upto_migration_prefix]
export PGHOST=${PGHOST:-/tmp} PGPORT=${PGPORT:-55432} PGUSER=${PGUSER:-postgres}
psql -qX -d postgres -c "drop database if exists t" -c "create database t" >/dev/null
export PGDATABASE=t
psql -qX -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
do $$ begin create role anon nologin; exception when others then null; end $$;
do $$ begin create role authenticated nologin; exception when others then null; end $$;
do $$ begin create role service_role nologin bypassrls; exception when others then null; end $$;
grant usage on schema public to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
create schema auth;
create table auth.users (id uuid primary key default gen_random_uuid(), email text, raw_user_meta_data jsonb default '{}');
create function auth.uid() returns uuid language sql stable as $f$ select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid $f$;
create function auth.role() returns text language sql stable as $f$ select coalesce(nullif(current_setting('request.jwt.claim.role', true),''),'authenticated') $f$;
create function auth.jwt() returns jsonb language sql stable as $f$ select '{}'::jsonb $f$;
-- Supabase kengaytmalari uchun soxta (stub) obyektlar — faqat lokal sinov
create schema extensions; create schema net; create schema vault; create schema cron; create schema storage;
create extension pgcrypto with schema extensions;
create table cron.job (jobid serial, jobname text);
create function cron.schedule(text, text, text) returns bigint language sql as $f$ select 1::bigint $f$;
create function cron.unschedule(bigint) returns boolean language sql as $f$ select true $f$;
create function cron.unschedule(text) returns boolean language sql as $f$ select true $f$;
create table net._http_response (id bigint, status_code int, content text, error_msg text, timed_out boolean);
create function net.http_post(url text, body jsonb default '{}', params jsonb default '{}', headers jsonb default '{}', timeout_milliseconds int default 5000) returns bigint language sql as $f$ select 1::bigint $f$;
create table vault.decrypted_secrets (name text, decrypted_secret text, updated_at timestamptz default now());
create type extensions.http_header as (field text, value text);
create type extensions.http_request as (method text, uri text, headers extensions.http_header[], content_type text, content text);
create type extensions.http_response as (status int, content_type text, headers extensions.http_header[], content text);
create function extensions.http_header(text, text) returns extensions.http_header language sql as $f$ select ($1,$2)::extensions.http_header $f$;
create function extensions.http(extensions.http_request) returns extensions.http_response language sql as $f$ select (599,'application/json',null,'{"ok":false}')::extensions.http_response $f$;
create function extensions.http_set_curlopt(text, text) returns boolean language sql as $f$ select true $f$;
create table storage.buckets (id text primary key, name text, public boolean);
create table storage.objects (id uuid default gen_random_uuid(), bucket_id text, name text, owner uuid);
alter table storage.objects enable row level security;
SQL
for f in "$(dirname "$0")/../migrations"/*.sql; do
  out=$(sed -E 's/create extension if not exists (pg_net|http|pg_cron|pgcrypto)( with schema extensions)?;/select 1;/I' "$f" | psql -qX -v ON_ERROR_STOP=1 2>&1) || { echo "FAILED: $(basename $f)"; echo "$out" | tail -5; exit 1; }
done
echo "migrations ok"
