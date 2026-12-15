-- Spendle: limite de uso da função que abre a nota fiscal na versão web
-- (supabase/functions/nfce). Sem este limite, alguém logado poderia usar a
-- função para fazer milhares de pedidos aos sites da Sefaz em nome do seu
-- projeto. Necessária para a leitura de nota na web: sem ela, a função
-- responde que a leitura está indisponível. Rode depois das anteriores;
-- pode rodar de novo sem problema.
--
-- A função chama nfce_allow() com o login da própria pessoa. Cada pessoa
-- pode abrir até 60 notas por hora, e o app inteiro até 3000 por hora.
-- Registros com mais de uma hora são apagados aos poucos.

create table if not exists public.nfce_requests (
  id bigint generated always as identity primary key,
  user_id uuid not null,
  at timestamptz not null default now()
);
alter table public.nfce_requests
  add column if not exists id bigint generated always as identity;
do $$
begin
  if not exists (select 1 from pg_constraint
                 where conrelid = 'public.nfce_requests'::regclass and contype = 'p') then
    alter table public.nfce_requests add primary key (id);
  end if;
end $$;
create index if not exists nfce_requests_user_at on public.nfce_requests (user_id, at);
create index if not exists nfce_requests_at on public.nfce_requests (at);
alter table public.nfce_requests enable row level security;
revoke all on public.nfce_requests from public, anon, authenticated;

create or replace function public.nfce_allow()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    return false;
  end if;
  -- Uma chamada por vez para cada pessoa, para várias ao mesmo tempo não
  -- passarem do limite.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('spendle.nfce:' || v_uid::text, 0));
  delete from public.nfce_requests
    where user_id = v_uid and at < now() - interval '1 hour';
  delete from public.nfce_requests
    where id in (select id from public.nfce_requests
                 where at < now() - interval '1 hour'
                 limit 100);
  if (select count(*) from public.nfce_requests
      where user_id = v_uid and at > now() - interval '1 hour') >= 60 then
    return false;
  end if;
  if (select count(*) from public.nfce_requests
      where at > now() - interval '1 hour') >= 3000 then
    return false;
  end if;
  insert into public.nfce_requests (user_id) values (v_uid);
  return true;
end $$;

revoke all on function public.nfce_allow() from public, anon;
grant execute on function public.nfce_allow() to authenticated;
