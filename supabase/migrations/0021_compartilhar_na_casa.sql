-- Spendle: escolher o que vai para a casa e o que fica só seu.
-- Rode depois da 0019 (e das outras que já rodou). Pode rodar de novo sem
-- problema.
--
-- Pensado para quem mora com alguém (a mãe, um irmão, um colega) e quer
-- dividir só uma parte: os vales que os dois usam, a lista do mercado, as
-- contas do carro. Os gastos pessoais continuam só de quem os lançou; isso
-- já era assim desde a 0004 (linha sem casa = só o dono vê).
--
-- O que faltava era levar para a casa algo que já existe como pessoal (e
-- trazer de volta). Antes só dava para lançar de novo dentro da casa.
--
-- share_with_household(tipo, id, casa):
--   tipo  'voucher'  vale, junto com os gastos lançados nele;
--         'market'   mercado da lista de compras, junto com os itens dele;
--         'expense'  conta do mês (fixa, parcela);
--         'one_off'  gasto avulso.
--   casa  a casa para onde vai, ou null para voltar a ser só seu.
--
-- Regras:
-- 1. Só quem lançou o item muda onde ele fica. Ninguém da casa consegue
--    tirar da casa (nem levar para outra) o vale, a lista ou a conta de
--    outra pessoa.
-- 2. Só vai para uma casa da qual a pessoa faz parte.
-- 3. Itens de empresa não vão para casas.
-- 4. Quando um vale ou uma lista sai da casa, o que as outras pessoas
--    lançaram nele (gastos no vale, itens na lista) vai junto e passa para o
--    nome de quem é o dono, para o saldo do vale continuar certo. Quem fica
--    na casa deixa de ver.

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
