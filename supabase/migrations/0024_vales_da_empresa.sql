-- Spendle: vales que uma empresa paga para as pessoas.
-- Rode depois da 0023 (e das outras que já rodou). Pode rodar de novo sem
-- problema: só cria o que ainda falta.
--
-- Antes, numa empresa, a aba Vales mostrava os vales pessoais, como se a
-- empresa recebesse vales. Uma empresa não recebe: ela paga e distribui.
-- Agora cada empresa tem os próprios vales (vale-refeição, vale-transporte...)
-- com quem recebe e quanto. O total entra nas despesas da empresa todo mês.
--
-- Os vales pessoais (tabela vouchers) não mudam em nada.

create table if not exists public.company_vouchers (
  id           uuid primary key,
  user_id      uuid not null default auth.uid() references auth.users on delete cascade,
  -- Excluir a empresa apaga junto os vales dela.
  company_id   uuid not null references public.companies on delete cascade,
  name         text not null default '',
  -- Dia do mês em que a empresa carrega o vale para as pessoas.
  pay_day      smallint not null default 1 check (pay_day between 1 and 31),
  -- Quem recebe e quanto: [{"id": "...", "name": "Ana", "amount_cents": 60000}]
  recipients   jsonb not null default '[]',
  -- Meses ("2026-12") em que a empresa já carregou o vale.
  paid_months  text[] not null default '{}',
  position     integer not null default 0,
  updated_at   timestamptz not null default now()
);

alter table public.company_vouchers drop constraint if exists company_vouchers_name_size;
alter table public.company_vouchers add constraint company_vouchers_name_size
  check (char_length(name) <= 100);
alter table public.company_vouchers drop constraint if exists company_vouchers_recipients_list;
alter table public.company_vouchers add constraint company_vouchers_recipients_list
  check (jsonb_typeof(recipients) = 'array' and jsonb_array_length(recipients) <= 500);
alter table public.company_vouchers drop constraint if exists company_vouchers_paid_months_size;
alter table public.company_vouchers add constraint company_vouchers_paid_months_size
  check (cardinality(paid_months) <= 600);

create index if not exists company_vouchers_user_idx on public.company_vouchers (user_id);
create index if not exists company_vouchers_company_idx on public.company_vouchers (company_id);

drop trigger if exists touch_updated_at on public.company_vouchers;
create trigger touch_updated_at before update on public.company_vouchers
  for each row execute function public.touch_updated_at();

-- Só o dono da empresa vê e mexe nos vales dela, e só numa empresa que é dele.
alter table public.company_vouchers enable row level security;
drop policy if exists "own rows" on public.company_vouchers;
create policy "own rows" on public.company_vouchers for all to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.companies c
       where c.id = company_id and c.user_id = (select auth.uid())));

revoke all on public.company_vouchers from anon;
grant select, insert, update, delete on public.company_vouchers to authenticated;

alter table public.company_vouchers replica identity full;
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public'
      and tablename = 'company_vouchers'
  ) then
    alter publication supabase_realtime add table public.company_vouchers;
  end if;
end $$;

-- "Baixar meus dados" leva os vales das empresas também ----------------------
-- É a mesma função da 0022, só com a tabela nova na lista (a 0023 não a muda).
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
    'profiles', 'contact_nicknames', 'company_vouchers']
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
