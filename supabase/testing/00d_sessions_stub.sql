-- Imitation minimale des connexions Supabase (auth.sessions).
create table if not exists auth.sessions (id uuid primary key, user_id uuid not null references auth.users(id) on delete cascade, created_at timestamptz default now(), updated_at timestamptz default now(), refreshed_at timestamp, not_after timestamptz, user_agent text);
-- Chez Supabase, pgcrypto est rangé dans « extensions ».
create schema if not exists extensions; create extension if not exists pgcrypto; alter extension pgcrypto set schema extensions; grant usage on schema extensions to anon, authenticated;
