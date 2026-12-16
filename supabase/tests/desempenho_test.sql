-- Testes da migração 0016 (regras de acesso mais rápidas).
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

-- O teste das casas roda a 0013 de novo, que volta as regras antigas. Rodar
-- a 0016 em seguida também testa que ela pode rodar mais de uma vez.
\i supabase/migrations/0016_desempenho.sql
\i supabase/migrations/0016_desempenho.sql

-- Nenhuma regra chama mais a função linha por linha.
select public.t_ok(not exists (
  select 1 from pg_policies
   where schemaname = 'public'
     and (coalesce(qual, '') ~ 'is_(household|goal)_member'
          or coalesce(with_check, '') ~ 'is_(household|goal)_member')),
  'nenhuma regra usa is_household_member ou is_goal_member por linha');
select public.t_ok(not has_function_privilege('anon', 'public.my_household_ids()', 'execute'),
  'anon não lista casas');

-- O app escuta estas tabelas filtrando por user_id (spendle_repository.dart).
-- Isso só é igual ao RLS se toda linha delas for de uma pessoa só.
select public.t_ok(not exists (
  select 1 from information_schema.columns
   where table_schema = 'public' and column_name in ('household_id', 'goal_id')
     and table_name in ('user_settings', 'extra_incomes', 'cards', 'products',
                        'financings', 'companies', 'salary_benefits')),
  'tabelas pessoais não têm casa nem meta');
select public.t_ok(not exists (
  select 1 from pg_policies
   where schemaname = 'public'
     and tablename in ('user_settings', 'extra_incomes', 'cards', 'products',
                       'financings', 'companies', 'salary_benefits')
     and (qual is distinct from '(user_id = ( SELECT auth.uid() AS uid))'
          or (with_check is not null
              and with_check <> '(user_id = ( SELECT auth.uid() AS uid))'))),
  'tabelas pessoais só deixam ver as linhas da própria conta');

-- Três pessoas: Jade e Kai numa casa e numa meta, Lia sozinha.
insert into auth.users (id, email) values
  ('f1000000-0000-0000-0000-000000000001', 'jade@x'),
  ('f2000000-0000-0000-0000-000000000002', 'kai@x'),
  ('f3000000-0000-0000-0000-000000000003', 'lia@x');
\set jade '''f1000000-0000-0000-0000-000000000001'''
\set kai '''f2000000-0000-0000-0000-000000000002'''
\set lia '''f3000000-0000-0000-0000-000000000003'''

select public.t_as(:jade, $$select public.create_household('Casa', 'Jade')$$) as h \gset
select public.t_as(:kai, format($$select public.join_household(%L, 'Kai')$$,
  (select invite_code from public.households where id = :'h')));
select public.t_as(:lia, $$select public.create_household('Casa da Lia', 'Lia')$$) as hl \gset
select public.t_as(:jade, $$select public.create_goal('Viagem', 1000, '2027-06', 'Jade')$$) as g \gset
select public.t_as(:kai, format($$select public.join_goal(%L, 'Kai')$$,
  (select invite_code from public.goals where id = :'g')));

select public.t_as(:jade, $$insert into public.expenses (id, name, start_month) values ('f0000000-0000-0000-0000-00000000000a', 'Jade só', '2026-12') returning id$$);
select public.t_as(:jade, format($$insert into public.expenses (id, name, start_month, household_id) values ('f0000000-0000-0000-0000-00000000000b', 'Da casa', '2026-12', %L) returning id$$, :'h'));
select public.t_as(:lia, format($$insert into public.expenses (id, name, start_month, household_id) values ('f0000000-0000-0000-0000-00000000000c', 'Da Lia', '2026-12', %L) returning id$$, :'hl'));
select public.t_as(:kai, format($$insert into public.goal_contributions (goal_id, amount_cents) values (%L, 100) returning id$$, :'g'));

-- O que cada um vê.
select public.t_ok(public.t_as(:kai, $$select string_agg(name, ',' order by name) from public.expenses$$) = 'Da casa',
  'Kai vê a despesa da casa e não a pessoal da Jade');
select public.t_ok(public.t_as(:lia, $$select string_agg(name, ',' order by name) from public.expenses$$) = 'Da Lia',
  'Lia vê só a dela');
select public.t_ok(public.t_as(:lia, $$select count(*)::text from public.households$$) = '1', 'Lia vê só a casa dela');
select public.t_ok(public.t_as(:lia, $$select count(*)::text from public.household_members$$) = '1', 'Lia não vê os membros da outra casa');
select public.t_ok(public.t_as(:jade, $$select count(*)::text from public.household_members$$) = '2', 'Jade vê os dois membros da casa');
select public.t_ok(public.t_as(:lia, $$select count(*)::text from public.goals$$) = '0', 'Lia não vê a meta');
select public.t_ok(public.t_as(:lia, $$select count(*)::text from public.goal_contributions$$) = '0', 'Lia não vê as contribuições');
select public.t_ok(public.t_as(:jade, $$select count(*)::text from public.goal_contributions$$) = '1', 'Jade vê a contribuição do Kai');

-- Lia não grava na casa dos outros nem na meta.
select public.t_ok(public.t_as(:lia, format($$with r as (update public.expenses set name = 'x' where household_id = %L returning 1) select count(*)::text from r$$, :'h')) = '0',
  'Lia não altera despesa da outra casa');
do $$
begin
  perform public.t_as('f3000000-0000-0000-0000-000000000003',
    format($q$insert into public.expenses (id, name, start_month, household_id) values (gen_random_uuid(), 'x', '2026-12', %L) returning id$q$,
      (select household_id from public.household_members where user_id = 'f1000000-0000-0000-0000-000000000001')));
  raise exception 'FALHOU: Lia lançou na casa da Jade';
exception when others then
  reset role;
  if sqlerrm like 'FALHOU%' then raise; end if;
end $$;
do $$
begin
  perform public.t_as('f3000000-0000-0000-0000-000000000003',
    format($q$insert into public.goal_contributions (goal_id, amount_cents) values (%L, 1) returning id$q$,
      (select goal_id from public.goal_members where user_id = 'f1000000-0000-0000-0000-000000000001')));
  raise exception 'FALHOU: Lia contribuiu na meta dos outros';
exception when others then
  reset role;
  if sqlerrm like 'FALHOU%' then raise; end if;
end $$;

select public.t_ok(public.t_as(:lia, format($$with r as (update public.households set name = 'x' where id = %L returning 1) select count(*)::text from r$$, :'h')) = '0',
  'Lia não muda o nome da casa dos outros');
select public.t_ok(public.t_as(:lia, format($$with r as (delete from public.households where id = %L returning 1) select count(*)::text from r$$, :'h')) = '0',
  'Lia não apaga a casa dos outros');
select public.t_ok(public.t_as(:kai, format($$with r as (delete from public.households where id = %L returning 1) select count(*)::text from r$$, :'h')) = '0',
  'Kai é membro mas não criou a casa, então não apaga');
select public.t_ok(public.t_as(:jade, $$with r as (update public.goal_contributions set amount_cents = 1 returning 1) select count(*)::text from r$$) = '0',
  'Jade não altera a contribuição do Kai');
select public.t_ok(public.t_as(:lia, $$with r as (delete from public.goal_contributions returning 1) select count(*)::text from r$$) = '0',
  'Lia não apaga contribuições da meta');
select public.t_ok(public.t_as(:kai, format($$with r as (update public.households set name = 'Casa nova' where id = %L returning 1) select count(*)::text from r$$, :'h')) = '1',
  'membro muda o nome da casa');

-- Kai sai da casa: deixa de ver a despesa dela.
select public.t_as(:kai, format($$delete from public.household_members where household_id = %L and user_id = %L returning 1$$, :'h', :kai));
select public.t_ok(public.t_as(:kai, $$select count(*)::text from public.expenses$$) = '0', 'quem saiu da casa não vê mais as despesas');
select public.t_ok(public.t_as(:jade, $$select count(*)::text from public.expenses where household_id is not null$$) = '1',
  'quem ficou continua vendo a despesa da casa');

drop function public.t_ok(boolean, text);
drop function public.t_as(uuid, text);
\o
\echo desempenho_test: ok
