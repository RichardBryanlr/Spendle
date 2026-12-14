-- Spendle: vários cartões, casas compartilhadas e memória de preços.
-- Rode depois de 0001, 0002 e 0003.

-- Cartões ---------------------------------------------------------------------
-- Só apelido, cor e dia de fechamento: nenhum número de cartão é guardado.
create table if not exists public.cards (
  id            uuid primary key,
  user_id       uuid not null default auth.uid() references auth.users on delete cascade,
  name          text not null default '',
  color         text not null default '4A6B32',
  closing_day   smallint not null default 1 check (closing_day between 1 and 31),
  position      integer not null default 0,
  updated_at    timestamptz not null default now()
);

-- Casas (despesas compartilhadas) ---------------------------------------------
create table if not exists public.households (
  id            uuid primary key default gen_random_uuid(),
  name          text not null default 'Casa',
  invite_code   text not null unique,
  -- equal = partes iguais; proportional = quem ganha mais paga mais;
  -- pooled = junta a renda, paga a casa e divide a sobra igualmente.
  split_mode    text not null default 'equal'
                check (split_mode in ('equal', 'proportional', 'pooled')),
  created_by    uuid not null default auth.uid() references auth.users on delete cascade,
  updated_at    timestamptz not null default now()
);

create table if not exists public.household_members (
  id            uuid primary key default gen_random_uuid(),
  household_id  uuid not null references public.households on delete cascade,
  user_id       uuid not null default auth.uid() references auth.users on delete cascade,
  display_name  text not null default '',
  -- Renda que a pessoa decidiu informar para a divisão (só os membros veem).
  income_cents  bigint not null default 0,
  updated_at    timestamptz not null default now(),
  unique (household_id, user_id)
);

-- Função usada pelas regras: "o usuário logado é membro desta casa?".
-- security definer evita recursão nas políticas de household_members.
create or replace function public.is_household_member(hid uuid)
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
  select exists (
    select 1 from public.household_members m
    where m.household_id = hid and m.user_id = (select auth.uid())
  );
$$;

-- Memória de produtos e preços -------------------------------------------------
create table if not exists public.products (
  id               uuid primary key,
  user_id          uuid not null default auth.uid() references auth.users on delete cascade,
  barcode          text,
  name             text not null default '',
  last_price_cents bigint not null default 0,
  prev_price_cents bigint,
  last_bought_on   date,
  updated_at       timestamptz not null default now()
);

-- Colunas novas nas tabelas existentes -----------------------------------------
alter table public.expenses
  add column if not exists card_id uuid references public.cards on delete set null,
  add column if not exists household_id uuid references public.households on delete cascade;

alter table public.one_off_expenses
  add column if not exists card_id uuid references public.cards on delete set null,
  add column if not exists household_id uuid references public.households on delete cascade;

alter table public.shopping_items
  add column if not exists barcode text,
  add column if not exists household_id uuid references public.households on delete cascade;

create index if not exists cards_user_idx            on public.cards (user_id);
create index if not exists members_user_idx          on public.household_members (user_id);
create index if not exists members_household_idx     on public.household_members (household_id);
create index if not exists products_user_idx         on public.products (user_id);
create index if not exists expenses_household_idx    on public.expenses (household_id);
create index if not exists one_off_household_idx     on public.one_off_expenses (household_id);
create index if not exists shopping_household_idx    on public.shopping_items (household_id);

-- Regras de acesso (RLS) --------------------------------------------------------
alter table public.cards enable row level security;
alter table public.products enable row level security;
alter table public.households enable row level security;
alter table public.household_members enable row level security;

drop policy if exists "own rows" on public.cards;
create policy "own rows" on public.cards for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists "own rows" on public.products;
create policy "own rows" on public.products for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- Casas: membros veem e editam; criar e entrar só pelas funções abaixo.
drop policy if exists "members read" on public.households;
create policy "members read" on public.households for select to authenticated
  using (public.is_household_member(id));
drop policy if exists "members update" on public.households;
create policy "members update" on public.households for update to authenticated
  using (public.is_household_member(id))
  with check (public.is_household_member(id));
drop policy if exists "creator delete" on public.households;
create policy "creator delete" on public.households for delete to authenticated
  using (created_by = (select auth.uid()));

drop policy if exists "members read" on public.household_members;
create policy "members read" on public.household_members for select to authenticated
  using (public.is_household_member(household_id));
drop policy if exists "self update" on public.household_members;
create policy "self update" on public.household_members for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));
drop policy if exists "self leave" on public.household_members;
create policy "self leave" on public.household_members for delete to authenticated
  using (user_id = (select auth.uid()));

-- Despesas, avulsos e lista de compras: as próprias linhas OU as da casa.
do $$
declare t text;
begin
  foreach t in array array['expenses','one_off_expenses','shopping_items']
  loop
    execute format('drop policy if exists "own rows" on public.%I', t);
    execute format('drop policy if exists "own or household rows" on public.%I', t);
    execute format('create policy "own or household rows" on public.%I for all to authenticated
                    using (user_id = (select auth.uid())
                           or (household_id is not null and public.is_household_member(household_id)))
                    with check (user_id = (select auth.uid())
                           or (household_id is not null and public.is_household_member(household_id)))', t);
  end loop;
end $$;

-- Funções para criar casa, entrar com código e sair ------------------------------
create or replace function public.create_household(p_name text, p_display_name text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_code text;
begin
  if (select auth.uid()) is null then
    raise exception 'Faça login primeiro';
  end if;
  loop
    v_code := upper(substr(md5(random()::text || clock_timestamp()::text), 1, 6));
    exit when not exists (select 1 from public.households where invite_code = v_code);
  end loop;
  insert into public.households (name, invite_code, created_by)
    values (coalesce(nullif(trim(p_name), ''), 'Casa'), v_code, (select auth.uid()))
    returning id into v_id;
  insert into public.household_members (household_id, user_id, display_name)
    values (v_id, (select auth.uid()), coalesce(trim(p_display_name), ''));
  return v_id;
end $$;

create or replace function public.join_household(p_code text, p_display_name text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if (select auth.uid()) is null then
    raise exception 'Faça login primeiro';
  end if;
  select id into v_id from public.households
    where invite_code = upper(trim(p_code));
  if v_id is null then
    raise exception 'Código de convite inválido';
  end if;
  insert into public.household_members (household_id, user_id, display_name)
    values (v_id, (select auth.uid()), coalesce(trim(p_display_name), ''))
    on conflict (household_id, user_id) do nothing;
  return v_id;
end $$;

revoke all on function public.create_household(text, text) from public, anon;
revoke all on function public.join_household(text, text) from public, anon;
revoke all on function public.is_household_member(uuid) from public, anon;
grant execute on function public.create_household(text, text) to authenticated;
grant execute on function public.join_household(text, text) to authenticated;
grant execute on function public.is_household_member(uuid) to authenticated;

-- updated_at, realtime e permissões das tabelas novas ---------------------------
do $$
declare t text;
begin
  foreach t in array array['cards','households','household_members','products']
  loop
    execute format('drop trigger if exists touch_updated_at on public.%I', t);
    execute format('create trigger touch_updated_at before update on public.%I
                    for each row execute function public.touch_updated_at()', t);
    execute format('alter table public.%I replica identity full', t);
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

grant select, insert, update, delete on public.cards, public.products to authenticated;
grant select, update, delete on public.households, public.household_members to authenticated;
