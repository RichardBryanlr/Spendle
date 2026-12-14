-- Spendle: esquema inicial.
-- Rode no Supabase: Dashboard > SQL Editor > cole este arquivo > Run.
--
-- Cada tabela tem user_id preenchido automaticamente com o usuário logado,
-- e políticas RLS garantem que ninguém lê ou altera dados de outra pessoa.
-- Todas entram na publicação "supabase_realtime" para sincronizar em tempo
-- real entre celular, computador e web.

-- Configurações (uma linha por usuário) ---------------------------------
create table if not exists public.user_settings (
  user_id       uuid primary key default auth.uid() references auth.users on delete cascade,
  salary_cents  bigint not null default 0,
  reserve_cents bigint not null default 0,
  closing_day   smallint not null default 1 check (closing_day between 1 and 31),
  theme         text not null default 'musgo_lima',
  updated_at    timestamptz not null default now()
);

-- Despesas mensais (recorrentes e parceladas) ----------------------------
create table if not exists public.expenses (
  id            uuid primary key,
  user_id       uuid not null default auth.uid() references auth.users on delete cascade,
  name          text not null default '',
  amount_cents  bigint not null default 0,
  start_month   text not null check (start_month ~ '^\d{4}-\d{2}$'),
  end_month     text check (end_month ~ '^\d{4}-\d{2}$'),
  installments  integer check (installments is null or installments >= 1),
  purchase_date date,
  paid_months   text[] not null default '{}',
  updated_at    timestamptz not null default now()
);

-- Gastos avulsos --------------------------------------------------------
create table if not exists public.one_off_expenses (
  id            uuid primary key,
  user_id       uuid not null default auth.uid() references auth.users on delete cascade,
  month         text not null check (month ~ '^\d{4}-\d{2}$'),
  name          text not null default '',
  amount_cents  bigint not null default 0,
  paid          boolean not null default false,
  updated_at    timestamptz not null default now()
);

-- Vales -----------------------------------------------------------------
create table if not exists public.vouchers (
  id            uuid primary key,
  user_id       uuid not null default auth.uid() references auth.users on delete cascade,
  name          text not null default '',
  amount_cents  bigint not null default 0,
  position      integer not null default 0,
  updated_at    timestamptz not null default now()
);

-- Gastos relacionados a vales -------------------------------------------
create table if not exists public.voucher_expenses (
  id            uuid primary key,
  user_id       uuid not null default auth.uid() references auth.users on delete cascade,
  month         text not null check (month ~ '^\d{4}-\d{2}$'),
  spent_on      date not null,
  category      text not null default '',
  name          text not null default '',
  amount_cents  bigint not null default 0,
  voucher_id    uuid references public.vouchers on delete set null,
  updated_at    timestamptz not null default now()
);

-- Lista de compras ------------------------------------------------------
create table if not exists public.shopping_items (
  id            uuid primary key,
  user_id       uuid not null default auth.uid() references auth.users on delete cascade,
  month         text not null check (month ~ '^\d{4}-\d{2}$'),
  name          text not null default '',
  price_cents   bigint not null default 0,
  quantity      integer not null default 1 check (quantity >= 1),
  checked       boolean not null default false,
  updated_at    timestamptz not null default now()
);

-- Índices -------------------------------------------------------------------
create index if not exists expenses_user_idx         on public.expenses (user_id);
create index if not exists one_off_user_month_idx    on public.one_off_expenses (user_id, month);
create index if not exists vouchers_user_idx         on public.vouchers (user_id);
create index if not exists voucher_exp_user_month_idx on public.voucher_expenses (user_id, month);
create index if not exists shopping_user_month_idx   on public.shopping_items (user_id, month);

-- updated_at automático -----------------------------------------------------
create or replace function public.touch_updated_at() returns trigger
language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['user_settings','expenses','one_off_expenses','vouchers','voucher_expenses','shopping_items']
  loop
    execute format('drop trigger if exists touch_updated_at on public.%I', t);
    execute format('create trigger touch_updated_at before update on public.%I
                    for each row execute function public.touch_updated_at()', t);

    -- RLS: cada usuário só enxerga as próprias linhas.
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "own rows" on public.%I', t);
    execute format('create policy "own rows" on public.%I for all to authenticated
                    using (user_id = (select auth.uid()))
                    with check (user_id = (select auth.uid()))', t);

    -- Realtime: exclusões precisam da linha completa para chegar aos clientes.
    execute format('alter table public.%I replica identity full', t);
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
