-- Spendle: férias e 13º salário. Rode depois das anteriores.
--
-- Guarda só o que a pessoa digita (salário bruto, datas, dias). Os valores
-- líquidos (INSS, IR, parcelas) são calculados no app
-- (lib/core/labor_benefits.dart). Cada linha é só do dono.

create table if not exists public.salary_benefits (
  id                  uuid primary key,
  user_id             uuid not null default auth.uid() references auth.users on delete cascade,
  -- vacation = férias; thirteenth = 13º salário.
  kind                text not null default 'vacation'
                      check (kind in ('vacation', 'thirteenth')),
  monthly_cents       bigint not null default 0 check (monthly_cents >= 0),
  variable_avg_cents  bigint not null default 0 check (variable_avg_cents >= 0),
  dependents          integer not null default 0 check (dependents between 0 and 20),
  -- Férias
  start_date          date,
  days                integer not null default 30 check (days between 1 and 30),
  sold_days           integer not null default 0 check (sold_days between 0 and 10),
  advance_13th        boolean not null default false,
  -- 13º
  year                integer check (year between 2000 and 2100),
  months              integer not null default 12 check (months between 0 and 12),
  admission_date      date,
  -- 1ª parcela do 13º realmente recebida (opcional; sem ela o app usa metade).
  first_installment_cents bigint check (first_installment_cents >= 0),
  updated_at          timestamptz not null default now()
);

create index if not exists salary_benefits_user_idx on public.salary_benefits (user_id);

alter table public.salary_benefits enable row level security;

drop policy if exists "own rows" on public.salary_benefits;
create policy "own rows" on public.salary_benefits for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop trigger if exists touch_updated_at on public.salary_benefits;
create trigger touch_updated_at before update on public.salary_benefits
  for each row execute function public.touch_updated_at();

alter table public.salary_benefits replica identity full;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'salary_benefits'
  ) then
    alter publication supabase_realtime add table public.salary_benefits;
  end if;
end $$;

grant select, insert, update, delete on public.salary_benefits to authenticated;
