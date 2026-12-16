-- Spendle: ninguém perde as próprias contas quando sai de uma casa.
-- Rode depois da 0013 (e das outras que já rodou). Pode rodar de novo sem
-- problema, inclusive depois de rodar de novo a 0013 ou a 0016.
--
-- Pensado para o fim de um relacionamento: o casal juntou os gastos numa
-- casa, se separou, e várias contas (parcelas no cartão de um, um
-- empréstimo, o aluguel) continuam rolando para um ou para o outro.
--
-- Antes desta migração:
-- * Quem saía (ou era tirado por quem criou a casa) deixava de ver tudo o
--   que tinha lançado na casa, inclusive as próprias parcelas.
-- * Apagar a casa apagava as despesas de todos os membros.
-- * Qualquer pessoa da casa apagava a conta lançada por outra.
--
-- Agora (só despesas do mês e gastos avulsos; vales, lista de compras e
-- mercados continuam como antes):
-- 1. Ao sair pela função leave_household, a pessoa escolhe o destino de
--    cada conta: "só comigo" (sai da casa e vira pessoal), "nós dois" (ela
--    leva uma cópia e a casa continua com a original) ou "fica na casa".
--    Contas lançadas por outra pessoa só podem ser copiadas, nunca tiradas
--    da casa.
-- 2. Quem sai sem escolher (app antigo, tirado por quem criou a casa) leva
--    uma cópia de cada conta que lançou e que ainda vai cair: parcelas e
--    contas com mês final que não terminaram, e avulsos deste mês em
--    diante. Contas fixas sem fim (aluguel, internet) e o histórico ficam
--    com a casa.
-- 3. O que fica na casa passa para o nome de quem continua lá, como já
--    acontecia quando alguém excluía a conta (0013).
-- 4. Apagar a casa não apaga mais nenhuma conta: cada uma volta para quem a
--    lançou, como pessoal. E quem criou só apaga a casa quando está sozinho
--    nela (com outras pessoas lá, sai em vez de apagar).
-- 5. Quando alguém apaga numa casa uma conta lançada por outra pessoa, a
--    conta sai da casa e volta para quem a lançou, como pessoal, em vez de
--    sumir. Ninguém leva a conta de outra pessoa para outra casa.
-- 6. Uma vez, ao rodar: quem já saiu de uma casa antes desta migração
--    recebe de volta, como pessoal, uma cópia das parcelas e contas com fim
--    que lançou lá e que ainda estão rolando (e dos avulsos deste mês em
--    diante). A casa continua com as originais, no nome de quem está lá.

do $$
begin
  if not exists (select 1 from pg_trigger
                  where tgname = 'spendle_keep_household_rows'
                    and tgrelid = 'auth.users'::regclass) then
    raise exception 'Rode a migração 0013 antes desta.';
  end if;
end $$;

-- 0. Ajudantes ---------------------------------------------------------------

-- Mês atual no horário de Brasília, no formato das colunas (YYYY-MM).
create or replace function public.spendle_current_month()
returns text
language sql
stable
set search_path = ''
as $$
  select to_char(now() at time zone 'America/Sao_Paulo', 'YYYY-MM');
$$;

-- Último mês em que a despesa cai (null = sem fim), como no app.
create or replace function public.expense_last_month(
  p_start text, p_end text, p_installments integer)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_installments is not null and p_installments > 1 then
      to_char(to_date(p_start || '-01', 'YYYY-MM-DD')
              + make_interval(months => p_installments - 1), 'YYYY-MM')
    else p_end
  end;
$$;

revoke all on function public.spendle_current_month() from public, anon, authenticated;
revoke all on function public.expense_last_month(text, text, integer) from public, anon, authenticated;

-- Conta que a pessoa leva por padrão ao sair: ainda vai cair e tem fim
-- (parcela ou conta com mês final), ou é um avulso deste mês em diante.
create or replace function public.household_row_follows_author(p_table text, p_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_ok boolean;
begin
  if p_table = 'expenses' then
    select public.expense_last_month(start_month, end_month, installments)
             >= public.spendle_current_month()
      into v_ok
      from public.expenses where id = p_id;
  elsif p_table = 'one_off_expenses' then
    select month >= public.spendle_current_month()
      into v_ok
      from public.one_off_expenses where id = p_id;
  end if;
  return coalesce(v_ok, false);
end $$;

revoke all on function public.household_row_follows_author(text, uuid) from public, anon, authenticated;

-- Copia uma conta da casa para a pessoa, como pessoal (mesmos meses pagos).
-- O cartão só vai junto se for da própria pessoa. Devolve o id da cópia.
create or replace function public.copy_household_row(p_table text, p_id uuid, p_to uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_new uuid := gen_random_uuid();
begin
  if p_table not in ('expenses', 'one_off_expenses') then
    raise exception 'Tabela inválida: %', p_table;
  end if;
  execute format(
    'insert into public.%1$I
       select (jsonb_populate_record(null::public.%1$I,
                 to_jsonb(x) || jsonb_build_object(
                   ''id'', $2, ''household_id'', null, ''company_id'', null,
                   ''user_id'', $3, ''updated_at'', now(),
                   ''card_id'', (select c.id from public.cards c
                                  where c.id = x.card_id and c.user_id = $3)))).*
         from public.%1$I x where x.id = $1', p_table)
    using p_id, v_new, p_to;
  -- Quem lança é sempre o usuário logado (keep_row_author); aqui a cópia é
  -- de quem sai, mesmo quando quem tira a pessoa é outra.
  perform set_config('spendle.reassigning', 'on', true);
  execute format('update public.%I set user_id = $2 where id = $1', p_table)
    using v_new, p_to;
  perform set_config('spendle.reassigning', '', true);
  return v_new;
end $$;

revoke all on function public.copy_household_row(text, uuid, uuid) from public, anon, authenticated;

-- 1. Quem sai fica com as próprias contas --------------------------------------
-- Roda logo depois que a linha de membro é apagada (sair, ser tirado), antes
-- do gatilho member_left da 0013 (os gatilhos rodam em ordem alfabética), que
-- passa a casa adiante ou a apaga.
--
-- Escolhas (só valem as que leave_household gravou para esta saída):
--   'mine'  = só comigo: a conta sai da casa (só para contas que a pessoa
--             lançou; numa conta de outra pessoa vale como 'both');
--   'both'  = nós dois: a pessoa leva uma cópia; a original fica na casa;
--   'house' = fica na casa.
create or replace function public.household_member_left_keep_rows()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_house uuid := old.household_id;
  v_leaver uuid := old.user_id;
  v_heir uuid;
  v_raw text;
  v_setting jsonb;
  v_choices jsonb := '{}';
  v_choice text;
  r record;
  t text;
begin
  if not exists (select 1 from public.households where id = v_house) then
    return null; -- a casa inteira está sendo apagada: cada conta volta para quem lançou
  end if;
  if not exists (select 1 from auth.users where id = v_leaver) then
    return null; -- exclusão de conta: a 0013 já passou as contas para a casa
  end if;

  v_raw := nullif(current_setting('spendle.leave_choices', true), '');
  if v_raw is not null then
    v_setting := v_raw::jsonb;
    if v_setting ->> 'household' = v_house::text
       and v_setting ->> 'user' = v_leaver::text then
      v_choices := coalesce(v_setting -> 'choices', '{}');
      perform set_config('spendle.leave_choices', '', true);
    end if;
  end if;

  v_heir := public.household_heir(v_house, v_leaver);
  if v_heir is null then
    -- Saiu a última pessoa: a casa vai ser apagada e cada conta volta para
    -- quem a lançou (item 4).
    return null;
  end if;

  foreach t in array array['expenses', 'one_off_expenses'] loop
    for r in execute format(
        'select id, user_id from public.%I where household_id = $1', t)
        using v_house loop
      v_choice := v_choices ->> r.id::text;
      if r.user_id = v_leaver then
        if v_choice not in ('mine', 'both', 'house') or v_choice is null then
          v_choice := case when public.household_row_follows_author(t, r.id)
                           then 'both' else 'house' end;
        end if;
        if v_choice = 'mine' then
          execute format('update public.%I set household_id = null where id = $1', t)
            using r.id;
        else
          if v_choice = 'both' then
            perform public.copy_household_row(t, r.id, v_leaver);
          end if;
          perform set_config('spendle.reassigning', 'on', true);
          execute format('update public.%I set user_id = $2 where id = $1', t)
            using r.id, v_heir;
          perform set_config('spendle.reassigning', '', true);
        end if;
      elsif v_choice in ('mine', 'both') then
        perform public.copy_household_row(t, r.id, v_leaver);
      end if;
    end loop;
  end loop;
  return null;
end $$;

revoke all on function public.household_member_left_keep_rows() from public, anon, authenticated;

drop trigger if exists keep_rows_on_leave on public.household_members;
create trigger keep_rows_on_leave after delete on public.household_members
  for each row execute function public.household_member_left_keep_rows();

-- Sair escolhendo o destino de cada conta. p_choices: {"<id da conta>":
-- "mine" | "both" | "house"}; contas fora da lista seguem o padrão.
create or replace function public.leave_household(p_household_id uuid, p_choices jsonb default '{}')
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'Faça login primeiro';
  end if;
  if p_choices is not null and jsonb_typeof(p_choices) <> 'object' then
    raise exception 'Escolhas inválidas';
  end if;
  if octet_length(coalesce(p_choices, '{}')::text) > 200000 then
    raise exception 'Escolhas demais';
  end if;
  perform set_config('spendle.leave_choices', jsonb_build_object(
    'household', p_household_id, 'user', v_uid,
    'choices', coalesce(p_choices, '{}'))::text, true);
  delete from public.household_members
    where household_id = p_household_id and user_id = v_uid;
  perform set_config('spendle.leave_choices', '', true);
end $$;

revoke all on function public.leave_household(uuid, jsonb) from public, anon;
grant execute on function public.leave_household(uuid, jsonb) to authenticated;

-- 2. Apagar a casa não apaga as contas -------------------------------------------
-- A ligação com a casa vira vazia e a conta fica pessoal de quem a lançou.
do $$
declare
  r record;
  t text;
begin
  foreach t in array array['expenses', 'one_off_expenses'] loop
    for r in
      select c.conname
      from pg_constraint c
      join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
      where c.contype = 'f'
        and c.conrelid = ('public.' || t)::regclass
        and c.confrelid = 'public.households'::regclass
        and a.attname = 'household_id'
        and c.confdeltype <> 'n'
    loop
      execute format('alter table public.%I drop constraint %I', t, r.conname);
      execute format('alter table public.%I add constraint %I foreign key (household_id)
                      references public.households on delete set null', t, r.conname);
    end loop;
  end loop;
end $$;

-- Quem criou só apaga a casa direto quando está sozinho nela. Com outras
-- pessoas lá, sai da casa (e ela passa adiante). Apagar pela saída do último
-- membro (gatilho member_left) continua funcionando.
create or replace function public.households_delete_only_alone()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if pg_trigger_depth() = 1
     and (select auth.uid()) is not null
     and exists (select 1 from public.household_members m
                  where m.household_id = old.id and m.user_id <> (select auth.uid())) then
    raise exception 'A casa tem outras pessoas. Para deixar a casa, use "Sair da casa".';
  end if;
  return old;
end $$;

revoke all on function public.households_delete_only_alone() from public, anon, authenticated;

drop trigger if exists delete_only_alone on public.households;
create trigger delete_only_alone before delete on public.households
  for each row execute function public.households_delete_only_alone();

-- 3. Ninguém apaga nem leva embora a conta de outra pessoa ------------------------
-- Apagar numa casa uma conta lançada por outra pessoa: a conta sai da casa e
-- volta para quem a lançou, como pessoal.
create or replace function public.household_row_delete_returns_to_author()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.household_id is not null
     and pg_trigger_depth() = 1
     and (select auth.uid()) is not null
     and old.user_id is distinct from (select auth.uid()) then
    execute format('update public.%I set household_id = null where id = $1', tg_table_name)
      using old.id;
    return null;
  end if;
  return old;
end $$;

-- Só quem lançou leva a conta para outra casa (tirar da casa sem apagar já
-- só funciona para quem lançou, pelas regras de acesso).
create or replace function public.household_row_keep_house()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.household_id is distinct from old.household_id
     and new.household_id is not null
     and pg_trigger_depth() = 1
     and (select auth.uid()) is not null
     and old.user_id is distinct from (select auth.uid()) then
    new.household_id := old.household_id;
  end if;
  return new;
end $$;

revoke all on function public.household_row_delete_returns_to_author() from public, anon, authenticated;
revoke all on function public.household_row_keep_house() from public, anon, authenticated;

do $$
declare t text;
begin
  foreach t in array array['expenses', 'one_off_expenses'] loop
    execute format('drop trigger if exists delete_returns_to_author on public.%I', t);
    execute format('create trigger delete_returns_to_author before delete on public.%I
                    for each row execute function public.household_row_delete_returns_to_author()', t);
    execute format('drop trigger if exists keep_house on public.%I', t);
    execute format('create trigger keep_house before update on public.%I
                    for each row execute function public.household_row_keep_house()', t);
  end loop;
end $$;

-- 4. Quem já saiu antes desta migração ------------------------------------------
-- Contas numa casa lançadas por quem não está mais nela (o app antigo deixava
-- tudo para trás). Quem saiu recebe uma cópia do que ainda vai cair e tem
-- fim; a original passa para o nome de quem está na casa. Em casa sem
-- ninguém, a conta que ainda vai cair volta para quem a lançou. Rodar de
-- novo não duplica: depois da primeira vez, essas contas já não são de
-- ex-membros.
do $$
declare
  r record;
  t text;
  v_heir uuid;
begin
  foreach t in array array['expenses', 'one_off_expenses'] loop
    for r in execute format(
        'select x.id, x.user_id, x.household_id from public.%I x
          where x.household_id is not null
            and not exists (select 1 from public.household_members m
                             where m.household_id = x.household_id
                               and m.user_id = x.user_id)', t) loop
      v_heir := public.household_heir(r.household_id, r.user_id);
      if v_heir is null then
        if public.household_row_follows_author(t, r.id) then
          execute format('update public.%I set household_id = null where id = $1', t)
            using r.id;
        end if;
      else
        if public.household_row_follows_author(t, r.id) then
          perform public.copy_household_row(t, r.id, r.user_id);
        end if;
        perform set_config('spendle.reassigning', 'on', true);
        execute format('update public.%I set user_id = $2 where id = $1', t)
          using r.id, v_heir;
        perform set_config('spendle.reassigning', '', true);
      end if;
    end loop;
  end loop;
end $$;
