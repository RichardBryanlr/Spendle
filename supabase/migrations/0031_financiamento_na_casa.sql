-- Spendle: financiamento na casa.
-- Rode depois da 0030 (e das outras que já rodou). Pode rodar de novo sem
-- problema.
--
-- Pensado para quem mora com a mãe num apartamento financiado: a mãe paga a
-- parcela e o filho manda a parte dele todo mês. Até aqui o financiamento era
-- só de quem lançou (0005). Agora ele pode ficar numa casa:
--
-- 1. Quem está na casa vê o financiamento (parcela, saldo devedor, quanto
--    falta), mas só quem lançou muda, marca como pago, amortiza ou apaga.
-- 2. Só vai para uma casa da qual a pessoa faz parte, pela mesma função das
--    outras contas: share_with_household('financing', id, casa).
-- 3. Quem sai da casa leva o financiamento que lançou: ele volta a ser
--    pessoal. Apagar a casa também devolve o financiamento para quem lançou.
-- 4. No modo "sem divisão" a parcela conta só para quem lançou (o app soma
--    na parte dela na casa); nos outros modos entra na divisão.
--
-- O app antigo escuta os financiamentos filtrando pela própria conta, então
-- não vê o financiamento que outra pessoa pôs na casa: pode rodar antes de
-- todo mundo atualizar o app.

alter table public.financings
  add column if not exists household_id uuid references public.households on delete set null;

create index if not exists financings_household_idx
  on public.financings (household_id) where household_id is not null;

-- Regras de acesso: ver o próprio e o da casa; mudar só o próprio.
alter table public.financings enable row level security;
drop policy if exists "own rows" on public.financings;
drop policy if exists "own or household read" on public.financings;
drop policy if exists "own insert" on public.financings;
drop policy if exists "own update" on public.financings;
drop policy if exists "own delete" on public.financings;

create policy "own or household read" on public.financings for select to authenticated
  using (user_id = (select auth.uid())
         or household_id = any ((select public.my_household_ids())::uuid[]));

create policy "own insert" on public.financings for insert to authenticated
  with check (user_id = (select auth.uid())
              and (household_id is null or household_id = any ((select public.my_household_ids())::uuid[])));

create policy "own update" on public.financings for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid())
              and (household_id is null or household_id = any ((select public.my_household_ids())::uuid[])));

create policy "own delete" on public.financings for delete to authenticated
  using (user_id = (select auth.uid()));

-- Quem sai da casa leva o financiamento que lançou.
create or replace function public.financings_follow_leaving_member()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.financings
     set household_id = null
   where household_id = old.household_id
     and user_id = old.user_id;
  return old;
end $$;

revoke all on function public.financings_follow_leaving_member() from public, anon, authenticated;

drop trigger if exists financings_follow_leaving_member on public.household_members;
create trigger financings_follow_leaving_member after delete on public.household_members
  for each row execute function public.financings_follow_leaving_member();

-- A mesma função da 0021, agora também com 'financing'.
create or replace function public.share_with_household(
  p_kind text, p_id uuid, p_household_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_table text;
  v_row jsonb;
  v_owner uuid;
  v_from uuid;
begin
  if v_uid is null then
    raise exception 'Faça login primeiro';
  end if;
  v_table := case p_kind
    when 'voucher' then 'vouchers'
    when 'market' then 'markets'
    when 'expense' then 'expenses'
    when 'one_off' then 'one_off_expenses'
    when 'financing' then 'financings'
  end;
  if v_table is null then
    raise exception 'Tipo inválido: %', p_kind;
  end if;

  execute format('select to_jsonb(x) from public.%I x where x.id = $1 for update', v_table)
    into v_row using p_id;
  if v_row is null then
    raise exception 'Item não encontrado';
  end if;
  v_owner := (v_row ->> 'user_id')::uuid;
  v_from := (v_row ->> 'household_id')::uuid;

  if v_owner is distinct from v_uid then
    -- Mesma mensagem para quem nem vê o item, para não dizer que ele existe.
    if v_from is null or not public.is_household_member(v_from) then
      raise exception 'Item não encontrado';
    end if;
    raise exception 'Só quem lançou pode mudar onde isso fica.';
  end if;
  if v_row ->> 'company_id' is not null then
    raise exception 'Itens de empresa não vão para casas.';
  end if;
  if p_household_id is not null and not public.is_household_member(p_household_id) then
    raise exception 'Você não faz parte dessa casa.';
  end if;
  if v_from is not distinct from p_household_id then
    return;
  end if;

  -- Libera a troca de autor (keep_row_author) só durante esta função.
  perform set_config('spendle.reassigning', 'on', true);

  if v_table = 'vouchers' then
    -- Os gastos lançados nesse vale vão junto. Saindo de uma casa, os gastos
    -- das outras pessoas no vale passam para o dono.
    update public.voucher_expenses
       set household_id = p_household_id,
           user_id = case when v_from is not null then v_uid else user_id end
     where voucher_id = p_id
       and household_id is not distinct from v_from;
  elsif v_table = 'markets' then
    update public.shopping_items
       set household_id = p_household_id,
           user_id = case when v_from is not null then v_uid else user_id end
     where market_id = p_id
       and household_id is not distinct from v_from
       and company_id is null;
  end if;

  execute format('update public.%I set household_id = $2 where id = $1', v_table)
    using p_id, p_household_id;

  perform set_config('spendle.reassigning', '', true);
end $$;

revoke all on function public.share_with_household(text, uuid, uuid) from public, anon;
grant execute on function public.share_with_household(text, uuid, uuid) to authenticated;
