-- Spendle: apoio por Pix. Rode depois das anteriores.
--
-- Os dados do Pix (chave aleatória, nome, cidade) e o link de cartão
-- ficam aqui, não no código do app. Todo usuário logado lê, porque é o que
-- aparece na tela "Apoiar o Spendle". Só quem está em app_admins altera.
--
-- Quem é o dono do app não fica neste arquivo: depois de rodar, cadastre
-- a sua conta com o comando do fim (troque o e-mail pelo seu).

-- 1. Quem administra o app -------------------------------------------------

create table if not exists public.app_admins (
  user_id    uuid primary key references auth.users on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.app_admins enable row level security;

-- Cada pessoa só consegue ver a própria linha (para o app saber se é dona).
-- Não há regra de inserir, alterar ou apagar: só o editor SQL do Supabase
-- mexe nesta tabela.
drop policy if exists "see self" on public.app_admins;
create policy "see self" on public.app_admins for select to authenticated
  using (user_id = (select auth.uid()));

grant select on public.app_admins to authenticated;

create or replace function public.is_app_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.app_admins where user_id = (select auth.uid())
  );
$$;

revoke all on function public.is_app_admin() from public;
grant execute on function public.is_app_admin() to authenticated;

-- 2. Dados do apoio (uma linha só, id = 1) ----------------------------------

create table if not exists public.support_settings (
  id          smallint primary key default 1 check (id = 1),
  pix_key     text not null default '' check (char_length(pix_key) <= 77),
  pix_name    text not null default '' check (char_length(pix_name) <= 25),
  pix_city    text not null default '' check (char_length(pix_city) <= 15),
  card_link   text not null default '' check (card_link = '' or card_link like 'https://%'),
  updated_by  uuid default auth.uid() references auth.users on delete set null,
  updated_at  timestamptz not null default now()
);

alter table public.support_settings enable row level security;

drop policy if exists "everyone reads" on public.support_settings;
create policy "everyone reads" on public.support_settings for select to authenticated
  using (true);

drop policy if exists "admin inserts" on public.support_settings;
create policy "admin inserts" on public.support_settings for insert to authenticated
  with check ((select public.is_app_admin()));

drop policy if exists "admin updates" on public.support_settings;
create policy "admin updates" on public.support_settings for update to authenticated
  using ((select public.is_app_admin()))
  with check ((select public.is_app_admin()));

drop trigger if exists touch_updated_at on public.support_settings;
create trigger touch_updated_at before update on public.support_settings
  for each row execute function public.touch_updated_at();

grant select, insert, update on public.support_settings to authenticated;

-- 3. Depois de rodar o arquivo, cadastre a sua conta como dona -------------
--
--   insert into public.app_admins (user_id)
--   select id from auth.users where email = 'seu-email@exemplo.com'
--   on conflict do nothing;
