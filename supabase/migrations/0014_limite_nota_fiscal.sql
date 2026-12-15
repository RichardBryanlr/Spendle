-- Spendle: limite de uso da função que abre a nota fiscal na versão web
-- (supabase/functions/nfce). Sem este limite, alguém logado poderia usar a
-- função para fazer milhares de pedidos aos sites da Sefaz em nome do seu
-- projeto. Rode depois das anteriores; pode rodar de novo sem problema.
--
-- A função chama nfce_allow() com o login da própria pessoa. Cada pessoa
-- pode abrir até 60 notas por hora. Os registros com mais de um dia são
-- apagados sozinhos.

create table if not exists public.nfce_requests (
  user_id uuid not null,
  at timestamptz not null default now()
);
create index if not exists nfce_requests_user_at on public.nfce_requests (user_id, at);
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
  delete from public.nfce_requests where at < now() - interval '1 day';
  if (select count(*) from public.nfce_requests
      where user_id = v_uid and at > now() - interval '1 hour') >= 60 then
    return false;
  end if;
  insert into public.nfce_requests (user_id) values (v_uid);
  return true;
end $$;

revoke all on function public.nfce_allow() from public, anon;
grant execute on function public.nfce_allow() to authenticated;
