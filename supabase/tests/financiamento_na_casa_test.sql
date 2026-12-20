-- Testes da migração 0031 (financiamento na casa).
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

-- Quantas linhas um comando mudou (update/delete com "returning 1").
create function public.t_changed(who uuid, cmd text) returns int
language plpgsql as $$
declare n int;
begin
  perform set_config('request.jwt.claim.sub', who::text, true);
  execute 'set local role authenticated';
  execute format('with x as (%s) select count(*) from x', cmd) into n;
  execute 'reset role';
  return n;
end $$;

-- Pode rodar de novo.
\i supabase/migrations/0031_financiamento_na_casa.sql
set client_min_messages = warning;

insert into auth.users (id, email) values
  ('a3100000-0000-0000-0000-000000000001', 'filho@x'),
  ('b3100000-0000-0000-0000-000000000002', 'mae@x'),
  ('c3100000-0000-0000-0000-000000000003', 'vizinha@x');
\set filho '''a3100000-0000-0000-0000-000000000001'''
\set mae '''b3100000-0000-0000-0000-000000000002'''
\set vizinha '''c3100000-0000-0000-0000-000000000003'''

-- A mãe cria a casa, o filho entra. A vizinha tem uma casa só dela.
select public.t_as(:mae, $$select public.create_household('Casa', 'Mãe')$$) as h \gset
select invite_code as code from public.households where id = :'h' \gset
select public.t_as(:filho, format($$select public.join_household(%L, 'Filho')$$, :'code'));
select public.t_as(:vizinha, $$select public.create_household('Casa da vizinha', 'Vizinha')$$) as hv \gset

-- A mãe lança o financiamento do apartamento, ainda pessoal.
select public.t_as(:mae, $$insert into public.financings (id, name, principal_cents, rate_percent, rate_period, system, term_months, first_month)
  values ('f3100000-0000-0000-0000-000000000001', 'Apartamento', 20478937, 0.596667, 'mes', 'price', 344, '2026-12') returning 1$$);
select public.t_ok(public.t_sees(:filho, 'financings') = 0, 'pessoal da mãe é só dela');

-- Ninguém lança financiamento no nome de outra pessoa nem numa casa de que
-- não faz parte.
select public.t_fails(:filho, format($$insert into public.financings (id, user_id, name, first_month)
  values ('f3100000-0000-0000-0000-000000000002', %L, 'Falso', '2026-12')$$, :mae),
  'filho não lança no nome da mãe', '%row-level security%');
select public.t_fails(:vizinha, format($$insert into public.financings (id, name, first_month, household_id)
  values ('f3100000-0000-0000-0000-000000000003', 'Intrusa', '2026-12', %L)$$, :'h'),
  'vizinha não lança na casa dos outros', '%row-level security%');
select public.t_fails(:filho, format($$select public.share_with_household('financing', 'f3100000-0000-0000-0000-000000000001', %L)$$, :'h'),
  'filho não leva o financiamento da mãe para a casa', '%não encontrado%');

-- A mãe leva para a casa: o filho passa a ver, a vizinha não.
select public.t_as(:mae, format($$select public.share_with_household('financing', 'f3100000-0000-0000-0000-000000000001', %L)::text$$, :'h'));
select public.t_ok(public.t_sees(:filho, 'financings') = 1, 'filho vê o financiamento da casa');
select public.t_ok(public.t_sees(:vizinha, 'financings') = 0, 'vizinha não vê');
select public.t_ok(user_id = :mae, 'o financiamento continua da mãe')
  from public.financings where id = 'f3100000-0000-0000-0000-000000000001';

-- Só a mãe muda, marca como pago ou apaga.
select public.t_ok(public.t_changed(:filho, $$update public.financings set paid_months = '{2026-12}'
  where id = 'f3100000-0000-0000-0000-000000000001' returning 1$$) = 0, 'filho não marca como pago');
select public.t_ok(public.t_changed(:filho, $$delete from public.financings
  where id = 'f3100000-0000-0000-0000-000000000001' returning 1$$) = 0, 'filho não apaga');
select public.t_fails(:filho, $$select public.share_with_household('financing', 'f3100000-0000-0000-0000-000000000001', null)$$,
  'filho não tira da casa', '%Só quem lançou%');
select public.t_ok(public.t_changed(:mae, $$update public.financings set paid_months = '{2026-12}'
  where id = 'f3100000-0000-0000-0000-000000000001' returning 1$$) = 1, 'mãe marca como pago');
select public.t_fails(:mae, format($$update public.financings set household_id = %L
  where id = 'f3100000-0000-0000-0000-000000000001'$$, :'hv'),
  'mãe não põe na casa da vizinha', '%row-level security%');
select public.t_fails(:mae, format($$select public.share_with_household('financing', 'f3100000-0000-0000-0000-000000000001', %L)$$, :'hv'),
  'nem pela função', '%não faz parte%');

-- Quando o filho sai, o financiamento da mãe continua na casa.
delete from public.household_members where household_id = :'h' and user_id = :filho;
select public.t_ok(household_id = :'h', 'financing da mãe fica na casa quando o filho sai')
  from public.financings where id = 'f3100000-0000-0000-0000-000000000001';
select public.t_ok(public.t_sees(:filho, 'financings') = 0, 'quem saiu deixa de ver');

-- Quando a mãe sai, ele volta a ser pessoal dela.
select public.t_as(:filho, format($$select public.join_household(%L, 'Filho')$$, :'code'));
delete from public.household_members where household_id = :'h' and user_id = :mae;
select public.t_ok(household_id is null and user_id = :mae, 'quem sai leva o financiamento')
  from public.financings where id = 'f3100000-0000-0000-0000-000000000001';
select public.t_ok(public.t_sees(:filho, 'financings') = 0, 'o filho deixa de ver');

-- Apagar a casa devolve o financiamento para quem lançou.
select public.t_as(:vizinha, $$insert into public.financings (id, name, first_month) values
  ('f3100000-0000-0000-0000-000000000004', 'Carro', '2026-12') returning 1$$);
select public.t_as(:vizinha, format($$select public.share_with_household('financing', 'f3100000-0000-0000-0000-000000000004', %L)::text$$, :'hv'));
delete from public.households where id = :'hv';
select public.t_ok(household_id is null and user_id = :vizinha, 'casa apagada: financiamento volta para quem lançou')
  from public.financings where id = 'f3100000-0000-0000-0000-000000000004';

drop function public.t_changed(uuid, text);
drop function public.t_sees(uuid, text, text);
drop function public.t_ok(boolean, text);
drop function public.t_fails(uuid, text, text, text);
drop function public.t_as(uuid, text);
\o
\echo financiamento_na_casa_test: ok
