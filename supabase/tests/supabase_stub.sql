-- O mínimo do Supabase para rodar as migrações num Postgres comum, só para
-- testes: os papéis, auth.users e auth.uid() (lido de request.jwt.claim.sub).
-- Nunca rode isto no seu projeto do Supabase.
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
end $$;
create schema auth;
create table auth.users (id uuid primary key, email text, phone text,
  created_at timestamptz not null default now(), last_sign_in_at timestamptz,
  email_confirmed_at timestamptz);
create function auth.uid() returns uuid language sql stable as
$$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;
create publication supabase_realtime;
