-- Spendle: empresas. Quem tem ou administra empresas lança as despesas de
-- cada uma separadas das pessoais. Rode depois de 0001 a 0005
-- (Dashboard > SQL Editor > cole este arquivo > Run). Pode rodar de novo
-- sem problema.
--
-- Nada do que já existe muda de lugar: as linhas atuais ficam com
-- company_id vazio, que é o "Pessoal". Só o dono vê as próprias empresas.

create table if not exists public.companies (
  id             uuid primary key,
  user_id        uuid not null default auth.uid() references auth.users on delete cascade,
  name           text not null default '',
  -- Receita que a empresa espera no mês (faz o papel do salário).
  revenue_cents  bigint not null default 0,
  -- Reserva para gastos avulsos da empresa.
  reserve_cents  bigint not null default 0,
  closing_day    smallint not null default 1 check (closing_day between 1 and 31),
  position       integer not null default 0,
  updated_at     timestamptz not null default now()
);

create index if not exists companies_user_idx on public.companies (user_id);

alter table public.companies enable row level security;

drop policy if exists "own rows" on public.companies;
create policy "own rows" on public.companies for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop trigger if exists touch_updated_at on public.companies;
create trigger touch_updated_at before update on public.companies
  for each row execute function public.touch_updated_at();

alter table public.companies replica identity full;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'companies'
  ) then
    alter publication supabase_realtime add table public.companies;
  end if;
end $$;

grant select, insert, update, delete on public.companies to authenticated;

-- De qual empresa é cada registro (vazio = pessoal) -----------------------------
-- Excluir uma empresa apaga junto o que é dela.
do $$
declare t text;
begin
  foreach t in array array['expenses','one_off_expenses','cards','extra_incomes','shopping_items']
  loop
    execute format('alter table public.%I add column if not exists company_id uuid
                    references public.companies on delete cascade', t);
    execute format('create index if not exists %I on public.%I (company_id)',
                   t || '_company_idx', t);
  end loop;
end $$;

-- Uma despesa é da empresa OU de uma casa, nunca das duas.
do $$
declare t text;
begin
  foreach t in array array['expenses','one_off_expenses','shopping_items']
  loop
    if not exists (
      select 1 from pg_constraint
      where conname = t || '_company_or_household'
        and conrelid = format('public.%I', t)::regclass
    ) then
      execute format('alter table public.%I add constraint %I
                      check (company_id is null or household_id is null)',
                     t, t || '_company_or_household');
    end if;
  end loop;
end $$;
