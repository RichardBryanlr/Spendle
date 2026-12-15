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

-- Roda o comando como a pessoa e confere que ele dá o erro esperado
-- (pattern: trecho da mensagem, com % como curinga).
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
select public.t_fails(:caio, format($$select public.join_household(%L, 'Caio')$$, :'code1'), 'limite de tentativas', '%Muitos códigos errados%');
select public.t_fails(:caio, 'select count(*) from public.invite_attempts', 'tentativas são privadas', '%permission denied%');

-- Só quem criou troca o código e tira alguém.
select public.t_fails(:bia, format($$select public.rotate_household_invite(%L)$$, :'h'), 'Bia não troca código', '%Só quem criou%');
select public.t_fails(:bia, format($$select public.remove_household_member(%L, %L)$$, :'h', :davi), 'Bia não tira Davi', '%Só quem criou%');
select public.t_as(:ana, format($$select public.rotate_household_invite(%L)$$, :'h')) as code2 \gset
select public.t_ok(:'code2' <> :'code1', 'código novo');
select public.t_as(:ana, format($$select public.remove_household_member(%L, %L)$$, :'h', :davi));
select public.t_ok(public.t_as(:davi, format($$select count(*) from public.expenses where household_id = %L$$, :'h'))::int = 0, 'removido não vê a casa');
select public.t_fails(:ana, format($$select public.remove_household_member(%L, %L)$$, :'h', :ana), 'não tira a si mesmo', '%Para sair da casa%');

-- Quem sai não vê nem mexe mais no que lançou na casa.
select public.t_as(:bia, format($$with d as (delete from public.household_members where household_id = %L and user_id = auth.uid() returning 1) select count(*) from d$$, :'h'));
select public.t_ok(public.t_as(:bia, $$select count(*) from public.expenses where id = '11111111-0000-0000-0000-000000000001'$$)::int = 0, 'ex-membro não vê a linha');
select public.t_fails(:caio, format($$insert into public.expenses (id, name, start_month, household_id) values (gen_random_uuid(), 'x', '2026-12', %L)$$, :'h'), 'quem é de fora não grava na casa', '%row-level security%');
select public.t_fails(:caio, $$insert into public.expenses (id, name, start_month) values (gen_random_uuid(), repeat('x', 300), '2026-12')$$, 'limite de tamanho', '%expenses_name_size%');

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
select public.t_fails(:davi, format($$select public.rotate_goal_invite(%L)$$, :'g'), 'Davi não troca código da meta', '%Só quem criou%');
select public.t_fails(:davi, format($$select public.remove_goal_member(%L, %L)$$, :'g', :bia), 'Davi não tira Bia', '%Só quem criou%');
select public.t_as(:davi, format($$with u as (update public.goals set created_by = auth.uid() where id = %L returning 1) select count(*) from u$$, :'g'));
select public.t_ok(created_by = :bia, 'Davi não vira dono da meta') from public.goals where id = :'g';
select public.t_ok(length(public.t_as(:bia, format($$select public.rotate_goal_invite(%L)$$, :'g'))) = 10, 'Bia troca código da meta');
select public.t_as(:bia, format($$select public.remove_goal_member(%L, %L)$$, :'g', :davi));
select public.t_ok(not exists (select 1 from public.goal_members where goal_id = :'g' and user_id = :davi), 'Davi fora da meta');

-- Chamada "só leitura" (GET na API): código certo e errado dão o mesmo
-- erro, então não dá para adivinhar sem gastar tentativas.
select public.t_as(:bia, $$select public.create_household('Casa da Bia', 'Bia')$$) as h3 \gset
select invite_code as code3 from public.households where id = :'h3' \gset
create function public.t_ro_error(who uuid, code text) returns text
language plpgsql as $$
declare msg text;
begin
  perform set_config('request.jwt.claim.sub', who::text, true);
  begin
    set local transaction_read_only = on;
    execute 'set local role authenticated';
    perform public.join_household(code, 'x');
    msg := 'sem erro';
    raise exception 'desfazer';
  exception when others then
    if msg is null then msg := sqlerrm; end if;
  end;
  return msg;
end $$;
select public.t_ok(public.t_ro_error(:davi, 'WRONGWRONG') = public.t_ro_error(:davi, :'code3'), 'só leitura: código certo e errado dão o mesmo erro');
select public.t_ok(public.t_ro_error(:davi, 'WRONGWRONG') like '%read-only%', 'só leitura dá erro');
drop function public.t_ro_error(uuid, text);
select public.t_ok(not exists (select 1 from public.household_members where household_id = :'h3' and user_id = :davi), 'só leitura não entra');
select public.t_ok(count(*) = 0, 'só leitura não deixa rastro') from public.invite_attempts where user_id = :davi;

-- Dados de antes da 0013: quem criou já tinha saído (o app antigo só apagava
-- a linha de membro) e um nome enorme. Rodar a 0013 de novo arruma.
insert into auth.users values ('f0000000-0000-0000-0000-000000000006', 'fabi@x');
\set fabi '''f0000000-0000-0000-0000-000000000006'''
select public.t_as(:fabi, format($$select public.join_household(%L, 'Fabi')$$, :'code3'));
select public.t_as(:bia, format($$insert into public.expenses (id, name, start_month, household_id) values ('22222222-0000-0000-0000-000000000002', 'Internet', '2026-12', %L) returning id$$, :'h3'));
alter table public.household_members disable trigger member_left;
delete from public.household_members where household_id = :'h3' and user_id = :bia;
alter table public.household_members enable trigger member_left;
alter table public.households drop constraint households_name_size;
update public.households set name = repeat('n', 300) where id = :'h3';
\i supabase/migrations/0013_seguranca_casas.sql
set client_min_messages = warning;
select public.t_ok(created_by = :fabi and char_length(name) = 100, 'casa passa para quem ficou e nome encurtado')
  from public.households where id = :'h3';
select public.t_fails(:bia, format($$select public.rotate_household_invite(%L)$$, :'h3'), 'quem saiu não troca código', '%Só quem criou%');

-- Quem exclui a conta não leva junto o que lançou na casa.
select public.t_as(:bia, format($$select public.join_household(%L, 'Bia')$$, (select invite_code from public.households where id = :'h3')));
update public.expenses set user_id = :bia where id = '22222222-0000-0000-0000-000000000002';
delete from auth.users where id = :bia;
select public.t_ok(user_id = :fabi, 'despesa da casa fica com quem ficou')
  from public.expenses where id = '22222222-0000-0000-0000-000000000002';

-- Ninguém lança em nome de outra pessoa nem troca o autor de uma linha.
select public.t_as(:fabi, format($$insert into public.expenses (id, name, start_month, household_id, user_id) values ('33333333-0000-0000-0000-000000000003', 'Água', '2026-12', %L, %L) returning id$$, :'h3', :davi));
select public.t_ok(user_id = :fabi, 'quem lança fica como autor')
  from public.expenses where id = '33333333-0000-0000-0000-000000000003';
select public.t_as(:fabi, format($$update public.expenses set user_id = %L, name = 'Água e esgoto' where id = '33333333-0000-0000-0000-000000000003' returning name$$, :davi));
select public.t_ok(user_id = :fabi and name = 'Água e esgoto', 'editar não troca o autor')
  from public.expenses where id = '33333333-0000-0000-0000-000000000003';

drop function public.t_ok(boolean, text);
drop function public.t_fails(uuid, text, text, text);
drop function public.t_as(uuid, text);
\o
\echo casas_convites_test: ok
