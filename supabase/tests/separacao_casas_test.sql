-- Testes da migração 0019 (sair de uma casa sem perder as próprias contas).
-- Rode com supabase/tests/run_tests.sh.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;
\o /dev/null

create function public.t_ok(cond boolean, what text) returns void
language plpgsql as $$
begin
  if cond is not true then raise exception 'FALHOU: %', what; end if;
end $$;

create function public.t_fails(who uuid, cmd text, what text, pattern text default '%') returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', who::text, true);
  begin
    execute 'set local role authenticated';
    execute cmd;
  exception when others then
    execute 'reset role';
    if sqlerrm not ilike pattern then
      raise exception 'FALHOU (erro diferente do esperado): % -> %', what, sqlerrm;
    end if;
    return;
  end;
  raise exception 'FALHOU (deveria dar erro): %', what;
end $$;

create function public.t_as(who uuid, cmd text) returns text
language plpgsql as $$
declare r text;
begin
  perform set_config('request.jwt.claim.sub', who::text, true);
  execute 'set local role authenticated';
  execute cmd into r;
  execute 'reset role';
  return r;
end $$;

-- Quantas contas a pessoa vê com esse nome (pessoais ou de casa).
create function public.t_count(who uuid, tbl text, name text, personal boolean default null) returns int
language plpgsql as $$
begin
  return public.t_as(who, format(
    'select count(*) from public.%I where name = %L %s', tbl, name,
    case personal when true then 'and household_id is null'
                  when false then 'and household_id is not null'
                  else '' end))::int;
end $$;

-- O teste da 0013 roda a 0013 de novo, que não mexe nesta; roda esta de novo
-- por garantia (também confere que ela pode rodar duas vezes).
\i supabase/migrations/0019_separacao_casas.sql
set client_min_messages = warning;

insert into auth.users (id, email) values
  ('a1000000-0000-0000-0000-000000000001', 'lara@x'),
  ('b1000000-0000-0000-0000-000000000002', 'theo@x'),
  ('c1000000-0000-0000-0000-000000000003', 'nina@x'),
  ('d1000000-0000-0000-0000-000000000004', 'rui@x');
\set lara '''a1000000-0000-0000-0000-000000000001'''
\set theo '''b1000000-0000-0000-0000-000000000002'''
\set nina '''c1000000-0000-0000-0000-000000000003'''
\set rui '''d1000000-0000-0000-0000-000000000004'''

select public.spendle_current_month() as cur \gset
select to_char(to_date(:'cur' || '-01', 'YYYY-MM-DD') - interval '6 months', 'YYYY-MM') as past \gset
select to_char(to_date(:'cur' || '-01', 'YYYY-MM-DD') - interval '2 months', 'YYYY-MM') as recent \gset
select to_char(to_date(:'cur' || '-01', 'YYYY-MM-DD') + interval '1 month', 'YYYY-MM') as next \gset

-- Lara cria a casa, Theo entra. Cada um com seu cartão.
select public.t_as(:lara, $$select public.create_household('Nosso apê', 'Lara')$$) as h \gset
select invite_code as code from public.households where id = :'h' \gset
select public.t_as(:theo, format($$select public.join_household(%L, 'Theo')$$, :'code'));
select public.t_as(:lara, $$insert into public.cards (id, name) values ('ca000000-0000-0000-0000-000000000001', 'Cartão da Lara') returning id$$);
select public.t_as(:theo, $$insert into public.cards (id, name) values ('cb000000-0000-0000-0000-000000000002', 'Cartão do Theo') returning id$$);

-- Contas da casa:
--   Lara: Sofá (10x no cartão dela, começou há 2 meses), Aluguel (fixo sem
--   fim), Geladeira (3x que já terminou), Mercado (avulso deste mês),
--   Celular (12x, vai escolher "nós dois"), Viagem (avulso do mês que vem,
--   vai escolher "fica na casa").
--   Theo: TV (12x no cartão dele), Internet (fixo), Notebook (6x).
select public.t_as(:lara, format($$insert into public.expenses (id, name, start_month, installments, card_id, paid_months, household_id) values
  ('e1000000-0000-0000-0000-000000000001', 'Sofá', %L, 10, 'ca000000-0000-0000-0000-000000000001', array[%L, %L], %L),
  ('e1000000-0000-0000-0000-000000000002', 'Aluguel', %L, null, null, '{}', %L),
  ('e1000000-0000-0000-0000-000000000003', 'Geladeira', %L, 3, null, '{}', %L),
  ('e1000000-0000-0000-0000-000000000004', 'Celular', %L, 12, null, '{}', %L) returning 1$$,
  :'recent', :'recent', :'cur', :'h', :'past', :'h', :'past', :'h', :'recent', :'h'));
select public.t_as(:lara, format($$insert into public.one_off_expenses (id, name, month, household_id) values
  ('f1000000-0000-0000-0000-000000000001', 'Mercado', %L, %L),
  ('f1000000-0000-0000-0000-000000000002', 'Viagem', %L, %L) returning 1$$,
  :'cur', :'h', :'next', :'h'));
select public.t_as(:theo, format($$insert into public.expenses (id, name, start_month, installments, card_id, household_id) values
  ('e2000000-0000-0000-0000-000000000001', 'TV', %L, 12, 'cb000000-0000-0000-0000-000000000002', %L),
  ('e2000000-0000-0000-0000-000000000002', 'Internet', %L, null, null, %L),
  ('e2000000-0000-0000-0000-000000000003', 'Notebook', %L, 6, null, %L) returning 1$$,
  :'recent', :'h', :'past', :'h', :'recent', :'h'));

-- Ninguém apaga a conta do outro: a TV volta para o Theo, como pessoal.
select public.t_as(:lara, $$with d as (delete from public.expenses where id = 'e2000000-0000-0000-0000-000000000001' returning 1) select count(*) from d$$);
select public.t_ok(household_id is null and user_id = :theo, 'conta apagada pela Lara volta para o Theo')
  from public.expenses where id = 'e2000000-0000-0000-0000-000000000001';
select public.t_ok(public.t_count(:theo, 'expenses', 'TV', true) = 1, 'Theo continua vendo a TV');
select public.t_ok(public.t_count(:lara, 'expenses', 'TV') = 0, 'Lara não vê mais a TV');
-- O Theo põe a TV de volta na casa (é dele, pode).
select public.t_as(:theo, format($$update public.expenses set household_id = %L where id = 'e2000000-0000-0000-0000-000000000001' returning 1$$, :'h'));
select public.t_ok(household_id = :'h', 'quem lançou põe de volta na casa')
  from public.expenses where id = 'e2000000-0000-0000-0000-000000000001';
-- Quem lançou apaga de verdade.
select public.t_as(:theo, $$insert into public.one_off_expenses (id, name, month) values ('f2000000-0000-0000-0000-000000000009', 'Rascunho', '2026-01') returning 1$$);
select public.t_as(:theo, format($$update public.one_off_expenses set household_id = %L where id = 'f2000000-0000-0000-0000-000000000009' returning 1$$, :'h'));
select public.t_as(:theo, $$with d as (delete from public.one_off_expenses where id = 'f2000000-0000-0000-0000-000000000009' returning 1) select count(*) from d$$);
select public.t_ok(not exists (select 1 from public.one_off_expenses where id = 'f2000000-0000-0000-0000-000000000009'), 'quem lançou apaga');

-- Ninguém leva a conta do outro para outra casa.
select public.t_as(:lara, $$select public.create_household('Casa da mãe', 'Lara')$$) as h2 \gset
select public.t_as(:lara, format($$update public.expenses set household_id = %L, name = 'Notebook' where id = 'e2000000-0000-0000-0000-000000000003' returning 1$$, :'h2'));
select public.t_ok(household_id = :'h', 'conta do Theo não vai para outra casa')
  from public.expenses where id = 'e2000000-0000-0000-0000-000000000003';
select public.t_fails(:lara, $$update public.expenses set household_id = null where id = 'e2000000-0000-0000-0000-000000000003'$$, 'Lara não tira a conta do Theo da casa', '%row-level security%');

-- Lara não apaga a casa com o Theo dentro.
select public.t_fails(:lara, format($$delete from public.households where id = %L$$, :'h'), 'apagar casa com gente dentro', '%outras pessoas%');

-- Lara sai escolhendo: Celular "nós dois", Viagem "fica na casa", TV do
-- Theo "nós dois" (cópia), Internet do Theo "mine" (vale como cópia).
select public.t_as(:lara, format($$select public.leave_household(%L, '{"e1000000-0000-0000-0000-000000000004": "both", "f1000000-0000-0000-0000-000000000002": "house", "e2000000-0000-0000-0000-000000000001": "both", "e2000000-0000-0000-0000-000000000002": "mine"}'::jsonb)::text$$, :'h'));

-- Sofá (parcela rolando, sem escolha): cópia para a Lara, com o cartão e os
-- meses pagos; a casa fica com a original no nome do Theo.
select public.t_ok(public.t_count(:lara, 'expenses', 'Sofá', true) = 1, 'Lara leva o sofá');
select public.t_ok(card_id = 'ca000000-0000-0000-0000-000000000001' and paid_months = array[:'recent', :'cur'] and installments = 10 and user_id = :lara,
                   'cópia com cartão dela e meses pagos')
  from public.expenses where name = 'Sofá' and household_id is null;
select public.t_ok(user_id = :theo, 'original do sofá fica com o Theo')
  from public.expenses where id = 'e1000000-0000-0000-0000-000000000001';
-- Aluguel (fixo sem fim) e Geladeira (terminou): ficam na casa.
select public.t_ok(public.t_count(:lara, 'expenses', 'Aluguel') = 0, 'aluguel fica na casa');
select public.t_ok(public.t_count(:lara, 'expenses', 'Geladeira') = 0, 'histórico fica na casa');
select public.t_ok(public.t_count(:theo, 'expenses', 'Aluguel', false) = 1, 'Theo continua com o aluguel');
select public.t_ok(user_id = :theo, 'aluguel passa para o Theo')
  from public.expenses where id = 'e1000000-0000-0000-0000-000000000002';
-- Mercado (avulso deste mês): cópia para ela.
select public.t_ok(public.t_count(:lara, 'one_off_expenses', 'Mercado', true) = 1, 'Lara leva o avulso do mês');
-- Celular "nós dois": cópia; Viagem "fica na casa": não leva.
select public.t_ok(public.t_count(:lara, 'expenses', 'Celular', true) = 1, 'nós dois: cópia');
select public.t_ok(public.t_count(:theo, 'expenses', 'Celular', false) = 1, 'nós dois: casa continua');
select public.t_ok(public.t_count(:lara, 'one_off_expenses', 'Viagem') = 0, 'fica na casa: não leva');
-- Contas do Theo: cópias, sem o cartão dele; a casa não perde nada.
select public.t_ok(card_id is null and user_id = :lara, 'cópia da TV sem o cartão do Theo')
  from public.expenses where name = 'TV' and household_id is null and user_id = :lara;
select public.t_ok(public.t_count(:lara, 'expenses', 'Internet', true) = 1, 'conta do outro: "mine" vira cópia');
select public.t_ok(public.t_count(:theo, 'expenses', 'Internet', false) = 1, 'Internet continua na casa');
select public.t_ok(public.t_count(:lara, 'expenses', 'Notebook') = 0, 'conta do outro sem escolha não vai');
select public.t_ok(public.t_count(:theo, 'expenses', 'TV', false) = 1 and public.t_count(:theo, 'expenses', 'Notebook', false) = 1, 'Theo não perde nada');
-- Escolhas valem só para essa saída.
select public.t_ok(coalesce(current_setting('spendle.leave_choices', true), '') = '', 'escolhas limpas');

-- "Só comigo": a conta sai da casa. Nina entra, lança e sai levando.
select public.t_as(:nina, format($$select public.join_household(%L, 'Nina')$$, :'code'));
select public.t_as(:nina, format($$insert into public.expenses (id, name, start_month, installments, household_id) values ('e3000000-0000-0000-0000-000000000001', 'Bicicleta', %L, 5, %L) returning 1$$, :'cur', :'h'));
select public.t_as(:nina, format($$select public.leave_household(%L, '{"e3000000-0000-0000-0000-000000000001": "mine"}'::jsonb)::text$$, :'h'));
select public.t_ok(household_id is null and user_id = :nina, 'só comigo: a conta sai da casa')
  from public.expenses where id = 'e3000000-0000-0000-0000-000000000001';
select public.t_ok(public.t_count(:theo, 'expenses', 'Bicicleta') = 0, 'a casa não fica com ela');

-- Tirado por quem criou: leva cópia do que lançou e ainda está rolando.
select public.t_as(:rui, format($$select public.join_household(%L, 'Rui')$$, :'code'));
select public.t_as(:rui, format($$insert into public.expenses (id, name, start_month, installments, household_id) values ('e4000000-0000-0000-0000-000000000001', 'Moto', %L, 24, %L) returning 1$$, :'recent', :'h'));
select public.t_as(:theo, format($$select public.remove_household_member(%L, %L)::text$$, :'h', :rui));
select public.t_ok(public.t_count(:rui, 'expenses', 'Moto', true) = 1, 'tirado da casa leva as próprias parcelas');
select public.t_ok(user_id = :theo, 'original fica com quem criou')
  from public.expenses where id = 'e4000000-0000-0000-0000-000000000001';

-- Saída pelo app antigo (apagar a linha de membro direto): mesmo padrão.
select public.t_as(:rui, format($$select public.join_household(%L, 'Rui')$$, :'code'));
select public.t_as(:rui, format($$insert into public.one_off_expenses (id, name, month, household_id) values ('f4000000-0000-0000-0000-000000000001', 'Pizza', %L, %L) returning 1$$, :'cur', :'h'));
select public.t_as(:rui, format($$with d as (delete from public.household_members where household_id = %L and user_id = auth.uid() returning 1) select count(*) from d$$, :'h'));
select public.t_ok(public.t_count(:rui, 'one_off_expenses', 'Pizza', true) = 1, 'app antigo: leva cópia');

-- Último a sair: a casa some e as contas voltam para quem lançou.
select public.t_as(:theo, format($$select public.leave_household(%L)::text$$, :'h'));
select public.t_ok(not exists (select 1 from public.households where id = :'h'), 'casa vazia some');
select public.t_ok(public.t_count(:theo, 'expenses', 'Aluguel', true) = 1 and public.t_count(:theo, 'expenses', 'TV', true) = 1
                   and public.t_count(:theo, 'expenses', 'Geladeira', true) = 1, 'Theo fica com tudo, como pessoal');

-- Quem criou apaga a casa sozinho: as contas não somem.
select public.t_as(:lara, format($$insert into public.expenses (id, name, start_month, household_id) values ('e1000000-0000-0000-0000-000000000009', 'Luz da mãe', %L, %L) returning 1$$, :'cur', :'h2'));
select public.t_as(:lara, format($$with d as (delete from public.households where id = %L returning 1) select count(*) from d$$, :'h2'));
select public.t_ok(household_id is null and user_id = :lara, 'apagar a casa não apaga a conta')
  from public.expenses where id = 'e1000000-0000-0000-0000-000000000009';

-- Quem saiu antes desta migração recebe as próprias parcelas de volta.
select public.t_as(:nina, $$select public.create_household('Antiga', 'Nina')$$) as h3 \gset
select invite_code as code3 from public.households where id = :'h3' \gset
select public.t_as(:rui, format($$select public.join_household(%L, 'Rui')$$, :'code3'));
select public.t_as(:rui, format($$insert into public.expenses (id, name, start_month, installments, household_id) values
  ('e4000000-0000-0000-0000-000000000002', 'Carro', %L, 36, %L),
  ('e4000000-0000-0000-0000-000000000003', 'Gás', %L, null, %L) returning 1$$, :'past', :'h3', :'past', :'h3'));
alter table public.household_members disable trigger keep_rows_on_leave;
delete from public.household_members where household_id = :'h3' and user_id = :rui;
alter table public.household_members enable trigger keep_rows_on_leave;
\i supabase/migrations/0019_separacao_casas.sql
set client_min_messages = warning;
select public.t_ok(public.t_count(:rui, 'expenses', 'Carro', true) = 1, 'ex-membro recebe a parcela de volta');
select public.t_ok(public.t_count(:rui, 'expenses', 'Gás') = 0, 'conta fixa sem fim fica na casa');
select public.t_ok(user_id = :nina, 'original passa para quem ficou')
  from public.expenses where id = 'e4000000-0000-0000-0000-000000000002';
\i supabase/migrations/0019_separacao_casas.sql
set client_min_messages = warning;
select public.t_ok(public.t_count(:rui, 'expenses', 'Carro', true) = 1, 'rodar de novo não duplica');

-- Ninguém chama as funções internas.
select public.t_fails(:rui, $$select public.copy_household_row('expenses', 'e4000000-0000-0000-0000-000000000002', auth.uid())$$, 'cópia só por dentro', '%permission denied%');

drop function public.t_count(uuid, text, text, boolean);
drop function public.t_ok(boolean, text);
drop function public.t_fails(uuid, text, text, text);
drop function public.t_as(uuid, text);
\o
\echo separacao_casas_test: ok
