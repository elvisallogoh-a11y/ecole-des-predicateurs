-- Uniquement pour tester en local sur un PostgreSQL ordinaire.
-- Imite ce que Supabase fournit déjà : rôles anon/authenticated, schéma auth, auth.uid().
-- NE PAS exécuter sur Supabase : le script s'arrête de lui-même s'il trouve déjà auth.users.
do $$ begin
  if to_regclass('auth.users') is not null then raise exception 'auth.users existe déjà : ce fichier est réservé aux tests locaux'; end if;
end $$;
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
end $$;
create schema if not exists auth;
create table if not exists auth.users (id uuid primary key, email text, raw_user_meta_data jsonb default '{}');
create or replace function auth.uid() returns uuid language sql stable as
  $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;
grant usage on schema public to anon, authenticated;
alter default privileges in schema public grant all on tables to anon, authenticated;
alter default privileges in schema public grant all on sequences to anon, authenticated;
alter default privileges in schema public grant execute on functions to anon, authenticated;
