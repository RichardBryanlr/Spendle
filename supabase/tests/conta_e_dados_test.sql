-- Testes da migração 0015 (baixar os dados e excluir a conta).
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
  perform set_config('request.jwt.claim.sub', coalesce(who::text, ''), true);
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

insert into auth.users values
  ('e1000000-0000-0000-0000-000000000001', 'gabi@x'),
  ('e2000000-0000-0000-0000-000000000002', 'hugo@x'),
  ('e3000000-0000-0000-0000-000000000003', 'iris@x');
\set gabi '''e1000000-0000-0000-0000-000000000001'''
\set hugo '''e2000000-0000-0000-0000-000000000002'''
\set iris '''e3000000-0000-0000-0000-000000000003'''

-- Gabi cria uma casa e uma meta; Hugo entra nas duas.
select public.t_as(:gabi, $$select public.create_household('Casa da Gabi', 'Gabi')$$) as h \gset
select public.t_as(:hugo, format($$select public.join_household(%L, 'Hugo')$$,
  (select invite_code from public.households where id = :'h')));
select public.t_as(:gabi, $$select public.create_goal('Viagem', 100000, '2027-06', 'Gabi')$$) as g \gset
select public.t_as(:hugo, format($$select public.join_goal(%L, 'Hugo')$$,
  (select invite_code from public.goals where id = :'g')));

select public.t_as(:gabi, $$insert into public.expenses (id, name, start_month) values ('e0000000-0000-0000-0000-00000000000a', 'Academia', '2026-12') returning id$$);
select public.t_as(:gabi, format($$insert into public.expenses (id, name, start_month, household_id) values ('e0000000-0000-0000-0000-00000000000b', 'Aluguel', '2026-12', %L) returning id$$, :'h'));
select public.t_as(:hugo, format($$insert into public.expenses (id, name, start_month, household_id) values ('e0000000-0000-0000-0000-00000000000c', 'Gás', '2026-12', %L) returning id$$, :'h'));
select public.t_as(:gabi, format($$insert into public.goal_contributions (goal_id, amount_cents) values (%L, 5000) returning id$$, :'g'));
select public.t_as(:hugo, format($$insert into public.goal_contributions (goal_id, amount_cents) values (%L, 7000) returning id$$, :'g'));

-- Baixar os dados: só o que é da Gabi, sem código de convite nem os outros.
select public.t_as(:gabi, $$select public.export_my_data()::text$$) as dump \gset
select public.t_ok((:'dump'::jsonb)->'conta'->>'email' = 'gabi@x', 'exportação traz o e-mail da conta');
select public.t_ok(jsonb_array_length((:'dump'::jsonb)->'expenses') = 2, 'exportação traz as duas despesas da Gabi');
select public.t_ok(not ((:'dump'::jsonb)->'expenses')::text like '%Gás%', 'exportação não traz despesa do Hugo');
select public.t_ok(jsonb_array_length((:'dump'::jsonb)->'goal_contributions') = 1, 'exportação traz só a contribuição da Gabi');
select public.t_ok(((:'dump'::jsonb)->'households'->0->>'owner')::boolean, 'exportação diz que a Gabi cuida da casa');
select public.t_ok(not (:'dump'::jsonb)::text like '%invite_code%', 'exportação não traz código de convite');
select public.t_ok(not (:'dump'::jsonb)::text like '%hugo@x%' and not (:'dump'::jsonb)::text like '%"Hugo"%', 'exportação não traz dados do Hugo');
select public.t_fails(null, $$select public.export_my_data()$$, 'sem login não exporta', '%Entre na conta%');
select public.t_ok(not has_function_privilege('anon', 'public.export_my_data()', 'execute'), 'anon não exporta');

-- A Gabi é administradora do app: a exportação diz isso.
insert into public.app_admins (user_id) values (:gabi);
select public.t_as(:gabi, $$select public.export_my_data()::text$$) as dump \gset
select public.t_ok(((:'dump'::jsonb)->'conta'->>'administrador')::boolean, 'exportação diz que a Gabi é administradora');
select public.t_ok((:'dump'::jsonb)->'conta' ? 'criada_em', 'exportação traz quando a conta foi criada');
delete from public.app_admins where user_id = :gabi;

-- Iris entra na casa, lança uma despesa e é removida: o que ficou na casa
-- não sai mais na exportação dela.
select public.t_as(:iris, format($$select public.join_household(%L, 'Iris')$$,
  (select invite_code from public.households where id = :'h')));
select public.t_as(:iris, format($$insert into public.expenses (id, name, start_month, household_id) values ('e0000000-0000-0000-0000-00000000000d', 'Luz', '2026-12', %L) returning id$$, :'h'));
select public.t_as(:iris, $$select jsonb_array_length(public.export_my_data()->'expenses')::text$$) as n \gset
select public.t_ok(:'n' = '1', 'membro vê a despesa que lançou na casa');
select public.t_as(:gabi, format($$select public.remove_household_member(%L, %L)::text$$, :'h', :iris));
select public.t_as(:iris, $$select public.export_my_data()::text$$) as dump \gset
select public.t_ok(jsonb_array_length((:'dump'::jsonb)->'expenses') = 0, 'quem saiu da casa não leva as despesas dela');
select public.t_ok(jsonb_array_length((:'dump'::jsonb)->'households') = 0, 'quem saiu da casa não vê a casa');

-- Excluir a conta: pede a palavra, não roda num GET (só leitura).
select public.t_fails(:gabi, $$select public.delete_my_account('sim')$$, 'excluir pede a palavra certa', '%Confirmação inválida%');
select public.t_fails(:gabi, $$select public.delete_my_account(null)$$, 'excluir sem palavra', '%Confirmação inválida%');
select public.t_fails(null, $$select public.delete_my_account('EXCLUIR')$$, 'sem login não exclui', '%Entre na conta%');
select public.t_ok(not has_function_privilege('anon', 'public.delete_my_account(text)', 'execute'), 'anon não exclui');
begin;
set local transaction read only;
select public.t_fails(:gabi, $$select public.delete_my_account('EXCLUIR')$$, 'não exclui numa leitura', '%read-only%');
rollback;
select public.t_ok(exists (select 1 from auth.users where id = :gabi), 'tentativas erradas não apagaram nada');

-- Iris não consegue excluir a Gabi: a função só apaga a própria conta.
select public.t_as(:iris, $$select public.delete_my_account('EXCLUIR')::text$$);
select public.t_ok(not exists (select 1 from auth.users where id = :iris), 'Iris excluiu a própria conta');
select public.t_ok(exists (select 1 from auth.users where id = :gabi), 'a Gabi continua lá');

-- Gabi exclui a conta.
select public.t_as(:gabi, $$select public.delete_my_account('EXCLUIR')::text$$);
select public.t_ok(not exists (select 1 from auth.users where id = :gabi), 'conta da Gabi apagada');
select public.t_ok(not exists (select 1 from public.expenses where id = 'e0000000-0000-0000-0000-00000000000a'), 'despesa pessoal apagada');
select public.t_ok(user_id = :hugo, 'aluguel da casa fica com o Hugo')
  from public.expenses where id = 'e0000000-0000-0000-0000-00000000000b';
select public.t_ok(exists (select 1 from public.expenses where id = 'e0000000-0000-0000-0000-00000000000c'), 'despesa do Hugo continua');
select public.t_ok(created_by = :hugo, 'a casa passa para o Hugo')
  from public.households where id = :'h';
select public.t_ok((select count(*) from public.goal_contributions where goal_id = :'g') = 1, 'só a contribuição do Hugo fica na meta');
select public.t_ok(created_by = :hugo, 'a meta passa para o Hugo')
  from public.goals where id = :'g';
select public.t_ok(not exists (select 1 from public.household_members where user_id = :gabi)
  and not exists (select 1 from public.goal_members where user_id = :gabi), 'Gabi saiu da casa e da meta');

-- Sem a regra da 0013 a exclusão para, para não apagar a casa dos outros.
alter table auth.users disable trigger spendle_keep_household_rows;
select public.t_fails(:hugo, $$select public.delete_my_account('EXCLUIR')$$, 'regra da 0013 desligada não exclui', '%0013%');
alter table auth.users enable trigger spendle_keep_household_rows;
drop trigger spendle_keep_household_rows on auth.users;
select public.t_fails(:hugo, $$select public.delete_my_account('EXCLUIR')$$, 'sem a 0013 não exclui', '%0013%');
-- Devolve a regra, para os testes seguintes acharem o banco como estava.
\o /dev/null
\i supabase/migrations/0013_seguranca_casas.sql

drop function public.t_ok(boolean, text);
drop function public.t_fails(uuid, text, text, text);
drop function public.t_as(uuid, text);
\o
\echo conta_e_dados_test: ok
