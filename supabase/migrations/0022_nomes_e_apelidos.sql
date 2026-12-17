-- Spendle: o seu nome e os apelidos que você dá às pessoas.
-- Rode depois da 0021 (e das outras que já rodou). Pode rodar de novo sem
-- problema: só cria o que ainda falta.
--
-- Antes, numa casa ou meta, cada pessoa aparecia com a parte do e-mail antes
-- do @ ("Richard.bryanlira"). Agora:
--
-- profiles: o nome que a pessoa escolheu para si, em Ajustes. Só ela lê e
--   muda esta linha. O app copia o nome para as casas e metas dela
--   (household_members e goal_members), que é o que os outros membros já
--   conseguem ler. Assim ninguém fica sabendo nada a mais sobre a pessoa.
--
-- contact_nicknames: o apelido que uma pessoa dá a outra ("meu amor"). Só
--   quem deu o apelido vê; a outra pessoa nunca fica sabendo.

-- 1. O seu nome -------------------------------------------------------------

create table if not exists public.profiles (
  user_id       uuid primary key default auth.uid() references auth.users on delete cascade,
  display_name  text not null default '',
  updated_at    timestamptz not null default now()
);

alter table public.profiles drop constraint if exists profiles_display_name_size;
alter table public.profiles add constraint profiles_display_name_size
  check (char_length(display_name) <= 100);

-- 2. Apelidos ---------------------------------------------------------------

create table if not exists public.contact_nicknames (
  id          uuid primary key,
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  contact_id  uuid not null references auth.users on delete cascade,
  nickname    text not null default '',
  updated_at  timestamptz not null default now(),
  unique (user_id, contact_id)
);

alter table public.contact_nicknames drop constraint if exists contact_nicknames_nickname_size;
alter table public.contact_nicknames add constraint contact_nicknames_nickname_size
  check (char_length(nickname) <= 100);
alter table public.contact_nicknames drop constraint if exists contact_nicknames_not_self;
alter table public.contact_nicknames add constraint contact_nicknames_not_self
  check (contact_id <> user_id);

-- Quem é o dono do apelido e de quem ele é não mudam numa edição.
create or replace function public.contact_nicknames_keep_owner()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.user_id := old.user_id;
  new.contact_id := old.contact_id;
  return new;
end $$;

drop trigger if exists keep_owner on public.contact_nicknames;
create trigger keep_owner before update on public.contact_nicknames
  for each row execute function public.contact_nicknames_keep_owner();

-- 3. Regras comuns ----------------------------------------------------------

drop trigger if exists touch_updated_at on public.profiles;
create trigger touch_updated_at before update on public.profiles
  for each row execute function public.touch_updated_at();
drop trigger if exists touch_updated_at on public.contact_nicknames;
create trigger touch_updated_at before update on public.contact_nicknames
  for each row execute function public.touch_updated_at();

-- Cada pessoa só vê e muda as próprias linhas.
alter table public.profiles enable row level security;
drop policy if exists "own rows" on public.profiles;
create policy "own rows" on public.profiles for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

alter table public.contact_nicknames enable row level security;
drop policy if exists "own rows" on public.contact_nicknames;
create policy "own rows" on public.contact_nicknames for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

revoke all on public.profiles from anon;
grant select, insert, update, delete on public.profiles to authenticated;
revoke all on public.contact_nicknames from anon;
grant select, insert, update, delete on public.contact_nicknames to authenticated;

create index if not exists contact_nicknames_contact_idx
  on public.contact_nicknames (contact_id);

alter table public.profiles replica identity full;
alter table public.contact_nicknames replica identity full;
do $$
declare t text;
begin
  foreach t in array array['profiles', 'contact_nicknames'] loop
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- 4. "Baixar meus dados" leva o nome e os apelidos também ---------------------
-- É a mesma função da 0018, só com as duas tabelas novas na lista.
create or replace function public.export_my_data()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_out jsonb;
  v_rows jsonb;
  v_filter text;
  t text;
begin
  if v_uid is null then
    raise exception 'Entre na conta para baixar os dados.' using errcode = '42501';
  end if;

  select jsonb_build_object(
           'formato', 'spendle-dados-v1',
           'gerado_em', now(),
           'conta', jsonb_build_object(
             'id', u.id, 'email', u.email, 'telefone', u.phone,
             'criada_em', u.created_at, 'ultimo_acesso', u.last_sign_in_at,
             'email_confirmado_em', u.email_confirmed_at,
             'administrador', exists (
               select 1 from public.app_admins a where a.user_id = u.id)))
    into v_out
    from auth.users u
   where u.id = v_uid;

  -- Tabelas em que cada linha é de uma pessoa (coluna user_id). Só as linhas
  -- da própria conta; linhas de outras pessoas da casa ficam de fora.
  foreach t in array array[
    'user_settings', 'expenses', 'one_off_expenses', 'vouchers',
    'voucher_expenses', 'shopping_items', 'extra_incomes', 'cards',
    'products', 'financings', 'companies', 'markets', 'salary_benefits',
    'goal_contributions', 'emergency_funds', 'emergency_moves',
    'profiles', 'contact_nicknames']
  loop
    if to_regclass('public.' || t) is null then
      continue;
    end if;
    -- Linha de uma casa só entra se a pessoa ainda é membro dela: o que ficou
    -- numa casa que ela deixou já não é dela para levar.
    v_filter := '';
    if exists (
      select 1 from information_schema.columns c
       where c.table_schema = 'public' and c.table_name = t
         and c.column_name = 'household_id') then
      v_filter := ' and (x.household_id is null or exists ('
        || 'select 1 from public.household_members hm '
        || 'where hm.household_id = x.household_id and hm.user_id = $1))';
    end if;
    if t = 'goal_contributions' then
      v_filter := ' and exists (select 1 from public.goal_members gm '
        || 'where gm.goal_id = x.goal_id and gm.user_id = $1)';
    end if;
    execute format(
      'select coalesce(jsonb_agg(to_jsonb(x)), ''[]'') from public.%I x where x.user_id = $1',
      t) || v_filter
      into v_rows
      using v_uid;
    v_out := v_out || jsonb_build_object(t, v_rows);
  end loop;

  -- Casas e metas: o nome e o apelido usado ali. O código de convite e os
  -- outros membros não entram, porque não são dados desta pessoa.
  v_out := v_out || jsonb_build_object('households', coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', h.id, 'name', h.name, 'display_name', m.display_name,
             'owner', h.created_by = v_uid))
      from public.household_members m
      join public.households h on h.id = m.household_id
     where m.user_id = v_uid), '[]'));

  if to_regclass('public.goal_members') is not null then
    v_out := v_out || jsonb_build_object('goals', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', g.id, 'name', g.name, 'display_name', m.display_name,
               'owner', g.created_by = v_uid))
        from public.goal_members m
        join public.goals g on g.id = m.goal_id
       where m.user_id = v_uid), '[]'));
  end if;

  return v_out;
end $$;

revoke all on function public.export_my_data() from public, anon;
grant execute on function public.export_my_data() to authenticated;
