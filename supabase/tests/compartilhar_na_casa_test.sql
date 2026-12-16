-- Testes da migração 0021 (escolher o que vai para a casa).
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

-- Quantas linhas a pessoa vê nessa tabela (com o filtro dado).
create function public.t_sees(who uuid, tbl text, cond text default 'true') returns int
language plpgsql as $$
begin
  return public.t_as(who, format('select count(*) from public.%I where %s', tbl, cond))::int;
end $$;

-- Pode rodar de novo.
\i supabase/migrations/0021_compartilhar_na_casa.sql
set client_min_messages = warning;

insert into auth.users (id, email) values
  ('a2000000-0000-0000-0000-000000000001', 'filho@x'),
  ('b2000000-0000-0000-0000-000000000002', 'mae@x'),
  ('c2000000-0000-0000-0000-000000000003', 'vizinha@x');
\set filho '''a2000000-0000-0000-0000-000000000001'''
\set mae '''b2000000-0000-0000-0000-000000000002'''
\set vizinha '''c2000000-0000-0000-0000-000000000003'''

select public.spendle_current_month() as cur \gset

-- Filho cria a casa, a mãe entra. A vizinha tem uma casa só dela.
select public.t_as(:filho, $$select public.create_household('Casa', 'Filho')$$) as h \gset
select invite_code as code from public.households where id = :'h' \gset
select public.t_as(:mae, format($$select public.join_household(%L, 'Mãe')$$, :'code'));
select public.t_as(:vizinha, $$select public.create_household('Casa da vizinha', 'Vizinha')$$) as hv \gset

-- Tudo do filho começa pessoal: vale com dois gastos, uma lista de mercado
-- com dois itens, contas do mês e avulsos.
select public.t_as(:filho, $$insert into public.vouchers (id, name, amount_cents) values
  ('f1000000-0000-0000-0000-000000000001', 'VR', 80000) returning 1$$);
select public.t_as(:filho, format($$insert into public.voucher_expenses (id, month, spent_on, category, name, amount_cents, voucher_id) values
  ('f2000000-0000-0000-0000-000000000001', %L, current_date, 'Mercado', 'Compra 1', 15000, 'f1000000-0000-0000-0000-000000000001'),
  ('f2000000-0000-0000-0000-000000000002', %L, current_date, 'Mercado', 'Compra 2', 9000, 'f1000000-0000-0000-0000-000000000001') returning 1$$, :'cur', :'cur'));
select public.t_as(:filho, $$insert into public.markets (id, name) values
  ('f3000000-0000-0000-0000-000000000001', 'Atacadão') returning 1$$);
select public.t_as(:filho, format($$insert into public.shopping_items (id, month, name, market_id) values
  ('f4000000-0000-0000-0000-000000000001', %L, 'Arroz', 'f3000000-0000-0000-0000-000000000001'),
  ('f4000000-0000-0000-0000-000000000002', %L, 'Café', 'f3000000-0000-0000-0000-000000000001') returning 1$$, :'cur', :'cur'));
select public.t_as(:filho, format($$insert into public.expenses (id, name, start_month, amount_cents) values
  ('f5000000-0000-0000-0000-000000000001', 'Seguro do carro', %L, 30000),
  ('f5000000-0000-0000-0000-000000000002', 'Academia', %L, 12000) returning 1$$, :'cur', :'cur'));
select public.t_as(:filho, format($$insert into public.one_off_expenses (id, name, month, amount_cents) values
  ('f6000000-0000-0000-0000-000000000001', 'Gasolina', %L, 25000),
  ('f6000000-0000-0000-0000-000000000002', 'Cinema', %L, 6000) returning 1$$, :'cur', :'cur'));

-- A mãe não vê nada pessoal do filho, nem consegue mexer.
select public.t_ok(public.t_sees(:mae, 'vouchers') = 0 and public.t_sees(:mae, 'voucher_expenses') = 0
                   and public.t_sees(:mae, 'markets') = 0 and public.t_sees(:mae, 'shopping_items') = 0
                   and public.t_sees(:mae, 'expenses') = 0 and public.t_sees(:mae, 'one_off_expenses') = 0,
                   'pessoal do filho é só dele');
select public.t_fails(:mae, format($$select public.share_with_household('voucher', 'f1000000-0000-0000-0000-000000000001', %L)$$, :'h'),
                      'mãe não leva o vale do filho para a casa', '%não encontrado%');

-- O filho leva o vale, a lista, o seguro e a gasolina para a casa.
select public.t_as(:filho, format($$select public.share_with_household('voucher', 'f1000000-0000-0000-0000-000000000001', %L)::text$$, :'h'));
select public.t_as(:filho, format($$select public.share_with_household('market', 'f3000000-0000-0000-0000-000000000001', %L)::text$$, :'h'));
select public.t_as(:filho, format($$select public.share_with_household('expense', 'f5000000-0000-0000-0000-000000000001', %L)::text$$, :'h'));
select public.t_as(:filho, format($$select public.share_with_household('one_off', 'f6000000-0000-0000-0000-000000000001', %L)::text$$, :'h'));

select public.t_ok(public.t_sees(:mae, 'vouchers') = 1 and public.t_sees(:mae, 'voucher_expenses') = 2,
                   'mãe vê o vale e os gastos dele');
select public.t_ok(public.t_sees(:mae, 'markets') = 1 and public.t_sees(:mae, 'shopping_items') = 2,
                   'mãe vê a lista do mercado');
select public.t_ok(public.t_sees(:mae, 'expenses') = 1 and public.t_sees(:mae, 'expenses', $$name = 'Seguro do carro'$$) = 1,
                   'mãe vê só a conta compartilhada');
select public.t_ok(public.t_sees(:mae, 'one_off_expenses') = 1 and public.t_sees(:mae, 'one_off_expenses', $$name = 'Gasolina'$$) = 1,
                   'mãe vê só o avulso compartilhado');
select public.t_ok(public.t_sees(:filho, 'vouchers') = 1 and public.t_sees(:filho, 'expenses') = 2,
                   'filho continua vendo tudo');
select public.t_ok(user_id = :filho, 'o vale continua do filho')
  from public.vouchers where id = 'f1000000-0000-0000-0000-000000000001';

-- A mãe usa o vale e a lista.
select public.t_as(:mae, format($$insert into public.voucher_expenses (id, month, spent_on, category, name, amount_cents, voucher_id, household_id) values
  ('f2000000-0000-0000-0000-000000000003', %L, current_date, 'Mercado', 'Compra da mãe', 5000, 'f1000000-0000-0000-0000-000000000001', %L) returning 1$$, :'cur', :'h'));
select public.t_as(:mae, format($$insert into public.shopping_items (id, month, name, market_id, household_id) values
  ('f4000000-0000-0000-0000-000000000003', %L, 'Feijão', 'f3000000-0000-0000-0000-000000000001', %L) returning 1$$, :'cur', :'h'));

-- Só o dono tira da casa.
select public.t_fails(:mae, $$select public.share_with_household('voucher', 'f1000000-0000-0000-0000-000000000001', null)$$,
                      'mãe não tira o vale do filho da casa', '%Só quem lançou%');
select public.t_fails(:mae, $$select public.share_with_household('expense', 'f5000000-0000-0000-0000-000000000001', null)$$,
                      'mãe não tira a conta do filho da casa', '%Só quem lançou%');
select public.t_fails(:mae, $$update public.vouchers set household_id = null where id = 'f1000000-0000-0000-0000-000000000001'$$,
                      'mãe não tira o vale da casa direto na tabela', '%row-level security%');

-- Ninguém leva para uma casa da qual não faz parte, nem itens de empresa.
select public.t_fails(:filho, format($$select public.share_with_household('expense', 'f5000000-0000-0000-0000-000000000002', %L)$$, :'hv'),
                      'filho não põe nada na casa da vizinha', '%não faz parte%');
select public.t_as(:filho, $$insert into public.companies (id, name) values ('f7000000-0000-0000-0000-000000000001', 'Loja') returning 1$$);
select public.t_as(:filho, format($$insert into public.expenses (id, name, start_month, company_id) values
  ('f5000000-0000-0000-0000-000000000003', 'Aluguel da loja', %L, 'f7000000-0000-0000-0000-000000000001') returning 1$$, :'cur'));
select public.t_fails(:filho, format($$select public.share_with_household('expense', 'f5000000-0000-0000-0000-000000000003', %L)$$, :'h'),
                      'item de empresa não vai para casa', '%empresa%');
select public.t_fails(:filho, format($$select public.share_with_household('carro', 'f5000000-0000-0000-0000-000000000001', %L)$$, :'h'),
                      'tipo inválido', '%inválido%');
select public.t_fails(:vizinha, $$select public.share_with_household('voucher', 'f1000000-0000-0000-0000-000000000001', null)$$,
                      'quem não é da casa nem sabe que o vale existe', '%não encontrado%');

-- O filho traz o vale e a lista de volta: a mãe deixa de ver tudo, e o que
-- ela lançou fica com o filho (o saldo do vale continua certo).
select public.t_as(:filho, $$select public.share_with_household('voucher', 'f1000000-0000-0000-0000-000000000001', null)::text$$);
select public.t_as(:filho, $$select public.share_with_household('market', 'f3000000-0000-0000-0000-000000000001', null)::text$$);
select public.t_ok(public.t_sees(:mae, 'vouchers') = 0 and public.t_sees(:mae, 'voucher_expenses') = 0
                   and public.t_sees(:mae, 'markets') = 0 and public.t_sees(:mae, 'shopping_items') = 0,
                   'mãe deixa de ver o vale e a lista');
select public.t_ok(public.t_sees(:filho, 'voucher_expenses', 'household_id is null and user_id = auth.uid()') = 3,
                   'os três gastos do vale ficam pessoais do filho');
select public.t_ok(public.t_sees(:filho, 'shopping_items', 'household_id is null and user_id = auth.uid()') = 3,
                   'os três itens da lista ficam pessoais do filho');

-- A conta continua na casa até o filho tirar.
select public.t_ok(public.t_sees(:mae, 'expenses') = 1, 'seguro continua na casa');
select public.t_as(:filho, $$select public.share_with_household('expense', 'f5000000-0000-0000-0000-000000000001', null)::text$$);
select public.t_ok(public.t_sees(:mae, 'expenses') = 0, 'seguro volta a ser só do filho');

-- Ninguém sem login usa a função.
select public.t_fails(:filho, $$set local role anon; select public.share_with_household('expense', 'f5000000-0000-0000-0000-000000000001', null)$$,
                      'anônimo não chama', '%permission denied%');

drop function public.t_sees(uuid, text, text);
drop function public.t_ok(boolean, text);
drop function public.t_fails(uuid, text, text, text);
drop function public.t_as(uuid, text);
\o
\echo compartilhar_na_casa_test: ok
