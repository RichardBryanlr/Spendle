-- Receita extra do mês (botão de "adicionar dinheiro" no topo da tela).
create table if not exists public.extra_incomes (
  id            uuid primary key,
  user_id       uuid not null default auth.uid() references auth.users on delete cascade,
  month         text not null check (month ~ '^\d{4}-\d{2}$'),
  amount_cents  bigint not null default 0,
  updated_at    timestamptz not null default now()
);

create index if not exists extra_incomes_user_month_idx on public.extra_incomes (user_id, month);

drop trigger if exists touch_updated_at on public.extra_incomes;
create trigger touch_updated_at before update on public.extra_incomes
  for each row execute function public.touch_updated_at();

alter table public.extra_incomes enable row level security;
drop policy if exists "own rows" on public.extra_incomes;
create policy "own rows" on public.extra_incomes for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

alter table public.extra_incomes replica identity full;
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'extra_incomes'
  ) then
    alter publication supabase_realtime add table public.extra_incomes;
  end if;
end $$;
