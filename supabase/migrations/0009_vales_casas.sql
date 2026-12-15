-- Spendle: vales compartilhados nas casas. Um vale pode ser de uma casa, e
-- aí todos da casa veem o vale, o valor dele e os gastos lançados nele, como
-- já acontece com a lista de compras. Rode depois de 0001 a 0004.
--
-- Também guarda o dia em que cada vale cai (renova). O padrão é o dia 1, que
-- é como o app já contava.
--
-- Os vales e gastos que já existem continuam pessoais (household_id vazio).
-- Pode rodar de novo sem problema: só mexe no que ainda falta.

alter table public.vouchers
  add column if not exists household_id uuid references public.households on delete cascade,
  add column if not exists reload_day smallint not null default 1
    check (reload_day between 1 and 31);

alter table public.voucher_expenses
  add column if not exists household_id uuid references public.households on delete cascade;

create index if not exists vouchers_household_idx     on public.vouchers (household_id);
create index if not exists voucher_exp_household_idx  on public.voucher_expenses (household_id);

-- Regras de acesso: os vales pessoais só para o dono; os vales de uma casa
-- (e os gastos neles) para quem está na casa. Quem sai da casa deixa de ver
-- os vales dela, e quem não está na casa não consegue pôr nada nela.
do $$
declare t text;
begin
  foreach t in array array['vouchers','voucher_expenses']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "own rows" on public.%I', t);
    execute format('drop policy if exists "own or household rows" on public.%I', t);
    execute format('create policy "own or household rows" on public.%I for all to authenticated
                    using ((household_id is null and user_id = (select auth.uid()))
                           or (household_id is not null and public.is_household_member(household_id)))
                    with check ((household_id is null and user_id = (select auth.uid()))
                           or (household_id is not null and public.is_household_member(household_id)))', t);

    -- Atualização na hora (a 0001 já faz isso; aqui só por garantia).
    execute format('alter table public.%I replica identity full', t);
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
