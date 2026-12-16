-- Spendle: reserva de emergência. Um valor guardado para imprevistos,
-- separado do dinheiro do dia a dia: uma meta (quanto quer ter) e o que
-- entrou e saiu dela, mês a mês. O que entra num mês sai do Saldo desse mês;
-- o que sai volta para ele. Tudo só da própria pessoa.
--
-- Rode depois de 0001 a 0017. Pode rodar de novo sem problema: só cria o
-- que ainda falta.

-- A meta: uma linha por pessoa.
create table if not exists public.emergency_funds (
  user_id       uuid primary key default auth.uid() references auth.users on delete cascade,
  target_cents  bigint not null default 0 check (target_cents >= 0 and target_cents <= 100000000000),
  updated_at    timestamptz not null default now()
);

-- O que entrou (positivo) e saiu (negativo) da reserva em cada mês.
create table if not exists public.emergency_moves (
  id            uuid primary key,
  user_id       uuid not null default auth.uid() references auth.users on delete cascade,
  month         text not null check (month ~ '^\d{4}-\d{2}$'),
  amount_cents  bigint not null check (amount_cents <> 0 and abs(amount_cents) <= 100000000000),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

create index if not exists emergency_moves_user_month
  on public.emergency_moves (user_id, month);

drop trigger if exists touch_updated_at on public.emergency_funds;
create trigger touch_updated_at before update on public.emergency_funds
  for each row execute function public.touch_updated_at();
drop trigger if exists touch_updated_at on public.emergency_moves;
create trigger touch_updated_at before update on public.emergency_moves
  for each row execute function public.touch_updated_at();

-- Cada pessoa só vê e muda a própria reserva.
alter table public.emergency_funds enable row level security;
drop policy if exists "own rows" on public.emergency_funds;
create policy "own rows" on public.emergency_funds for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

alter table public.emergency_moves enable row level security;
drop policy if exists "own rows" on public.emergency_moves;
create policy "own rows" on public.emergency_moves for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

revoke all on public.emergency_funds from anon;
grant select, insert, update, delete on public.emergency_funds to authenticated;
revoke all on public.emergency_moves from anon;
grant select, insert, update, delete on public.emergency_moves to authenticated;

alter table public.emergency_funds replica identity full;
alter table public.emergency_moves replica identity full;
do $$
declare t text;
begin
  foreach t in array array['emergency_funds', 'emergency_moves'] loop
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- "Baixar meus dados" (0015) passa a levar a reserva de emergência também.
-- É a mesma função, só com as tabelas novas na lista.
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
    'goal_contributions', 'emergency_funds', 'emergency_moves']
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
