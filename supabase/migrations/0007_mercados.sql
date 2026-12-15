-- Spendle: mercados na lista de compras. Cada mercado tem a sua lista em cada
-- mês, com itens, preços e quantidades próprios. Rode depois de 0001 a 0006.
--
-- A lista que já existe vai para um mercado chamado "Meu mercado" (um para a
-- lista pessoal de cada pessoa, um para cada casa e um para cada empresa).
-- Dá para renomear no app.
--
-- Pode rodar de novo sem problema: só mexe no que ainda falta. Se rodar esta
-- antes da 0006_empresas.sql, rode esta de novo depois dela, para os
-- mercados ganharem a coluna da empresa.

create table if not exists public.markets (
  id            uuid primary key,
  user_id       uuid not null default auth.uid() references auth.users on delete cascade,
  -- Mercado de uma casa (lista compartilhada). null = mercado pessoal.
  household_id  uuid references public.households on delete cascade,
  name          text not null default '',
  position      integer not null default 0,
  updated_at    timestamptz not null default now()
);

alter table public.shopping_items
  add column if not exists market_id uuid references public.markets on delete cascade;

create index if not exists markets_user_idx       on public.markets (user_id);
create index if not exists markets_household_idx  on public.markets (household_id);
create index if not exists shopping_market_idx    on public.shopping_items (market_id);

-- Mercado de uma empresa (só quando a tabela de empresas já existe).
do $$
begin
  if to_regclass('public.companies') is not null then
    alter table public.markets
      add column if not exists company_id uuid references public.companies on delete cascade;
    create index if not exists markets_company_idx on public.markets (company_id);
    if not exists (
      select 1 from pg_constraint
      where conname = 'markets_company_or_household'
        and conrelid = 'public.markets'::regclass
    ) then
      alter table public.markets add constraint markets_company_or_household
        check (company_id is null or household_id is null);
    end if;
  end if;
end $$;

-- Regras de acesso: os próprios mercados OU os da casa (igual à lista).
alter table public.markets enable row level security;

drop policy if exists "own or household rows" on public.markets;
create policy "own or household rows" on public.markets for all to authenticated
  using (user_id = (select auth.uid())
         or (household_id is not null and public.is_household_member(household_id)))
  with check (user_id = (select auth.uid())
         or (household_id is not null and public.is_household_member(household_id)));

drop trigger if exists touch_updated_at on public.markets;
create trigger touch_updated_at before update on public.markets
  for each row execute function public.touch_updated_at();

alter table public.markets replica identity full;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'markets'
  ) then
    alter publication supabase_realtime add table public.markets;
  end if;
end $$;

grant select, insert, update, delete on public.markets to authenticated;

-- Lista que já existe -> "Meu mercado" -------------------------------------------
-- Um mercado por lista: pessoal (de cada pessoa), de cada casa e de cada
-- empresa. A empresa só entra na conta se as duas tabelas já têm a coluna.
do $$
declare
  g record;
  v_id uuid;
  v_company boolean;
begin
  v_company := exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'shopping_items'
        and column_name = 'company_id')
    and exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'markets'
        and column_name = 'company_id');
  for g in execute format(
    'select household_id, %s as company_id,
            case when household_id is null then user_id end as owner,
            (array_agg(user_id))[1] as any_user
     from public.shopping_items
     where market_id is null
     group by 1, 2, 3',
    case when v_company then 'company_id' else 'null::uuid' end)
  loop
    v_id := gen_random_uuid();
    if v_company then
      insert into public.markets (id, user_id, household_id, company_id, name)
        values (v_id, coalesce(g.owner, g.any_user), g.household_id, g.company_id, 'Meu mercado');
      update public.shopping_items
        set market_id = v_id
        where market_id is null
          and household_id is not distinct from g.household_id
          and company_id is not distinct from g.company_id
          and (g.household_id is not null or user_id = g.owner);
    else
      insert into public.markets (id, user_id, household_id, name)
        values (v_id, coalesce(g.owner, g.any_user), g.household_id, 'Meu mercado');
      update public.shopping_items
        set market_id = v_id
        where market_id is null
          and household_id is not distinct from g.household_id
          and (g.household_id is not null or user_id = g.owner);
    end if;
  end loop;
end $$;
