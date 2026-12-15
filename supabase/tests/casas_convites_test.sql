-- Testes da migração 0013 (casas, metas e convites). Cada verificação que
-- falha para o script com erro. Rode com supabase/tests/run_tests.sh.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;
\o /dev/null

create function public.t_ok(cond boolean, what text) returns void
language plpgsql as $$
begin
  if cond is not true then raise exception 'FALHOU: %', what; end if;
end $$;

-- Roda o comando como a pessoa e confere que ele dá erro.
create function public.t_fails(who uuid, cmd text, what text) returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', who::text, true);
  begin
    execute 'set local role authenticated';
    execute cmd;
  exception when others then
    execute 'reset role';
    return;
  end;
  raise exception 'FALHOU (deveria dar erro): %', what;
end $$;

-- Roda o comando como a pessoa e devolve o primeiro valor.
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
  ('a0000000-0000-0000-0000-000000000001', 'ana@x'),
  ('b0000000-0000-0000-0000-000000000002', 'bia@x'),
  ('c0000000-0000-0000-0000-000000000003', 'caio@x'),
  ('d0000000-0000-0000-0000-000000000004', 'davi@x');
\set ana '''a0000000-0000-0000-0000-000000000001'''
\set bia '''b0000000-0000-0000-0000-000000000002'''
\set caio '''c0000000-0000-0000-0000-000000000003'''
\set davi '''d0000000-0000-0000-0000-000000000004'''

-- Ana cria a casa; Bia e Davi entram.
select public.t_as(:ana, $$select public.create_household('Apê', 'Ana')$$) as h \gset
select invite_code as code1 from public.households where id = :'h' \gset
select public.t_ok(:'code1' ~ '^[A-HJ-NP-Z2-9]{10}$', 'código com 10 caracteres');
select public.t_ok(public.t_as(:bia, format($$select public.join_household(%L, 'Bia')$$, lower(:'code1'))) = :'h', 'entrar com código minúsculo');
select public.t_ok(public.t_as(:davi, format($$select public.join_household(%L, 'Davi')$$, :'code1')) = :'h', 'Davi entra');
select public.t_as(:bia, format($$insert into public.expenses (id, name, start_month, household_id) values ('11111111-0000-0000-0000-000000000001', 'Luz', '2026-12', %L) returning id$$, :'h'));

-- Bia não vira dona nem troca o código direto na tabela.
select public.t_as(:bia, format($$with u as (update public.households set created_by = %L, invite_code = 'AAAAAAAAAA', name = 'Novo' where id = %L returning 1) select count(*) from u$$, :bia, :'h'));
select public.t_ok(created_by = :ana and invite_code = :'code1' and name = 'Novo', 'dono e código fixos, nome muda')
  from public.households where id = :'h';

-- Bia não leva a própria linha de membro para a casa de outra pessoa.
select public.t_as(:caio, $$select public.create_household('Casa do Caio', 'Caio')$$) as h2 \gset
select public.t_as(:bia, format($$with u as (update public.household_members set household_id = %L where user_id = auth.uid() returning 1) select count(*) from u$$, :'h2'));
select public.t_ok(not exists (select 1 from public.household_members where household_id = :'h2' and user_id = :bia), 'sem pular de casa');

-- Código errado: devolve vazio e conta; na 11ª tentativa na hora, bloqueia.
select public.t_ok(public.t_as(:caio, $$select public.join_household('ZZZZZZZZZZ', 'x')$$) is null, 'código errado devolve vazio');
select public.t_as(:caio, format($$select public.join_household(%L, 'x')$$, 'ZZZZZZZZZ' || i)) from generate_series(1, 9) i;
select public.t_fails(:caio, format($$select public.join_household(%L, 'Caio')$$, :'code1'), 'limite de tentativas');
select public.t_fails(:caio, 'select count(*) from public.invite_attempts', 'tentativas são privadas');

-- Só quem criou troca o código e tira alguém.
select public.t_fails(:bia, format($$select public.rotate_household_invite(%L)$$, :'h'), 'Bia não troca código');
select public.t_fails(:bia, format($$select public.remove_household_member(%L, %L)$$, :'h', :davi), 'Bia não tira Davi');
select public.t_as(:ana, format($$select public.rotate_household_invite(%L)$$, :'h')) as code2 \gset
select public.t_ok(:'code2' <> :'code1', 'código novo');
select public.t_as(:ana, format($$select public.remove_household_member(%L, %L)$$, :'h', :davi));
select public.t_ok(public.t_as(:davi, format($$select count(*) from public.expenses where household_id = %L$$, :'h'))::int = 0, 'removido não vê a casa');
select public.t_fails(:ana, format($$select public.remove_household_member(%L, %L)$$, :'h', :ana), 'não tira a si mesmo');

-- Quem sai não vê nem mexe mais no que lançou na casa.
select public.t_as(:bia, format($$with d as (delete from public.household_members where household_id = %L and user_id = auth.uid() returning 1) select count(*) from d$$, :'h'));
select public.t_ok(public.t_as(:bia, $$select count(*) from public.expenses where id = '11111111-0000-0000-0000-000000000001'$$)::int = 0, 'ex-membro não vê a linha');
select public.t_fails(:caio, format($$insert into public.expenses (id, name, start_month, household_id) values (gen_random_uuid(), 'x', '2026-12', %L)$$, :'h'), 'quem é de fora não grava na casa');
select public.t_fails(:caio, $$insert into public.expenses (id, name, start_month) values (gen_random_uuid(), repeat('x', 300), '2026-12')$$, 'limite de tamanho');

-- Ana sai: a casa passa para quem ficou. Último sai: a casa some.
select public.t_as(:davi, format($$select public.join_household(%L, 'Davi')$$, :'code2'));
delete from auth.users where id = :ana;
select public.t_ok(created_by = :davi, 'casa passa adiante quando a conta de quem criou é apagada')
  from public.households where id = :'h';
select public.t_as(:davi, format($$with d as (delete from public.household_members where household_id = %L returning 1) select count(*) from d$$, :'h'));
select public.t_ok(not exists (select 1 from public.households where id = :'h'), 'casa vazia some');

-- Metas: mesmas regras (Caio já gastou as tentativas da hora; usa o Davi).
select public.t_as(:bia, $$select public.create_goal('Viagem', 1000, null, 'Bia')$$) as g \gset
select invite_code as gcode from public.goals where id = :'g' \gset
select public.t_as(:davi, format($$select public.join_goal(%L, 'Davi')$$, :'gcode'));
select public.t_fails(:davi, format($$select public.rotate_goal_invite(%L)$$, :'g'), 'Davi não troca código da meta');
select public.t_fails(:davi, format($$select public.remove_goal_member(%L, %L)$$, :'g', :bia), 'Davi não tira Bia');
select public.t_as(:davi, format($$with u as (update public.goals set created_by = auth.uid() where id = %L returning 1) select count(*) from u$$, :'g'));
select public.t_ok(created_by = :bia, 'Davi não vira dono da meta') from public.goals where id = :'g';
select public.t_ok(length(public.t_as(:bia, format($$select public.rotate_goal_invite(%L)$$, :'g'))) = 10, 'Bia troca código da meta');
select public.t_as(:bia, format($$select public.remove_goal_member(%L, %L)$$, :'g', :davi));
select public.t_ok(not exists (select 1 from public.goal_members where goal_id = :'g' and user_id = :davi), 'Davi fora da meta');

drop function public.t_ok(boolean, text);
drop function public.t_fails(uuid, text, text);
drop function public.t_as(uuid, text);
\o
\echo casas_convites_test: ok
