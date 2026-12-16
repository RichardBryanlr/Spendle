-- Spendle: o banco continua rápido com muita gente usando.
-- Rode depois da 0013. Pode rodar de novo sem problema. Se rodar de novo
-- qualquer migração anterior (a 0013, por exemplo), rode esta de novo em
-- seguida: as antigas trazem de volta as regras lentas (quem vê o quê não
-- muda, só a velocidade).
--
-- 1. As regras de acesso das casas e metas chamavam is_household_member()
--    e is_goal_member() linha por linha. Cada vez que alguém abria o app, o
--    banco passava por todas as linhas de casas de todas as pessoas (num
--    teste com 20 mil contas, 176 ms por tabela; agora menos de 1 ms). As
--    regras agora pegam uma vez a lista das casas e metas da pessoa e usam
--    o índice. Quem vê o quê não muda.
-- 2. Índices nas colunas usadas ao apagar um cartão, um vale ou uma conta.

do $$
begin
  if not exists (select 1 from pg_trigger
                  where tgname = 'spendle_keep_household_rows'
                    and tgrelid = 'auth.users'::regclass) then
    raise exception 'Rode a migração 0013 antes desta.';
  end if;
end $$;

-- 1. Listas das casas e metas da pessoa -------------------------------------

create or replace function public.my_household_ids()
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(m.household_id), '{}')
    from public.household_members m
   where m.user_id = (select auth.uid());
$$;

create or replace function public.my_goal_ids()
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(m.goal_id), '{}')
    from public.goal_members m
   where m.user_id = (select auth.uid());
$$;

revoke all on function public.my_household_ids() from public, anon;
revoke all on function public.my_goal_ids() from public, anon;
grant execute on function public.my_household_ids() to authenticated;
grant execute on function public.my_goal_ids() to authenticated;

-- 2. Regras de acesso -------------------------------------------------------
-- Antes de mudar qualquer regra, confere que todas existem, para não parar
-- no meio.

do $$
declare
  r record;
begin
  for r in select * from (values
      ('households', 'members read'), ('households', 'members update'),
      ('households', 'creator delete'), ('household_members', 'members read'),
      ('goals', 'members read'), ('goals', 'members update'),
      ('goals', 'creator delete'), ('goal_members', 'members read'),
      ('goal_contributions', 'members read'), ('goal_contributions', 'own insert'),
      ('goal_contributions', 'own update'), ('goal_contributions', 'own delete'),
      ('expenses', 'own or household rows'), ('one_off_expenses', 'own or household rows'),
      ('shopping_items', 'own or household rows'), ('vouchers', 'own or household rows'),
      ('voucher_expenses', 'own or household rows')) v(tbl, pol)
  loop
    if not exists (select 1 from pg_policies
                    where schemaname = 'public' and tablename = r.tbl
                      and policyname = r.pol) then
      raise exception 'Falta a regra "%" em %. Rode as migrações anteriores antes.',
        r.pol, r.tbl;
    end if;
  end loop;
end $$;
-- "(select ...)::uuid[]" faz o banco calcular a lista uma vez por consulta.

do $$
declare
  t text;
  rule text := '(household_id is null and user_id = (select auth.uid()))
                or household_id = any ((select public.my_household_ids())::uuid[])';
begin
  foreach t in array array['expenses', 'one_off_expenses', 'shopping_items',
                           'markets', 'vouchers', 'voucher_expenses'] loop
    if to_regclass('public.' || t) is null then
      continue;
    end if;
    execute format('alter policy "own or household rows" on public.%I
                      using (%s) with check (%s)', t, rule, rule);
  end loop;
end $$;

alter policy "members read" on public.households
  using (id = any ((select public.my_household_ids())::uuid[]));
alter policy "members update" on public.households
  using (id = any ((select public.my_household_ids())::uuid[]))
  with check (id = any ((select public.my_household_ids())::uuid[]));
alter policy "creator delete" on public.households
  using (created_by = (select auth.uid())
         and id = any ((select public.my_household_ids())::uuid[]));

alter policy "members read" on public.household_members
  using (household_id = any ((select public.my_household_ids())::uuid[]));

alter policy "members read" on public.goals
  using (id = any ((select public.my_goal_ids())::uuid[]));
alter policy "members update" on public.goals
  using (id = any ((select public.my_goal_ids())::uuid[]))
  with check (id = any ((select public.my_goal_ids())::uuid[]));
alter policy "creator delete" on public.goals
  using (created_by = (select auth.uid())
         and id = any ((select public.my_goal_ids())::uuid[]));

alter policy "members read" on public.goal_members
  using (goal_id = any ((select public.my_goal_ids())::uuid[]));

alter policy "members read" on public.goal_contributions
  using (goal_id = any ((select public.my_goal_ids())::uuid[]));
alter policy "own insert" on public.goal_contributions
  with check (user_id = (select auth.uid())
              and goal_id = any ((select public.my_goal_ids())::uuid[]));
alter policy "own update" on public.goal_contributions
  using (user_id = (select auth.uid())
         and goal_id = any ((select public.my_goal_ids())::uuid[]))
  with check (user_id = (select auth.uid())
              and goal_id = any ((select public.my_goal_ids())::uuid[]));
alter policy "own delete" on public.goal_contributions
  using (user_id = (select auth.uid())
         and goal_id = any ((select public.my_goal_ids())::uuid[]));

-- 3. Índices que faltavam ---------------------------------------------------

create index if not exists expenses_card_idx           on public.expenses (card_id);
create index if not exists one_off_expenses_card_idx   on public.one_off_expenses (card_id);
create index if not exists voucher_expenses_voucher_idx on public.voucher_expenses (voucher_id);
create index if not exists goal_contributions_user_idx on public.goal_contributions (user_id);
create index if not exists households_created_by_idx   on public.households (created_by);
create index if not exists goals_created_by_idx        on public.goals (created_by);
