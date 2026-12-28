-- Imitation de pg_net : garde les appels au lieu de les envoyer.
create schema if not exists net;
create table if not exists net.calls (id bigint generated always as identity, url text, body jsonb);
create or replace function net.http_post(url text, body jsonb default '{}', params jsonb default '{}', headers jsonb default '{}', timeout_milliseconds int default 5000) returns bigint
language sql security definer as $$ insert into net.calls (url, body) values ($1, $2) returning id $$;
