-- Testes da migração 0022 (o seu nome e os apelidos).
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
  ('d9000000-0000-0000-0000-000000000091', 'lia-nomes@x'),
  ('da000000-0000-0000-0000-0000000000a2', 'teo-nomes@x');
\set lia '''d9000000-0000-0000-0000-000000000091'''
\set teo '''da000000-0000-0000-0000-0000000000a2'''

-- Lia escolhe o próprio nome.
select public.t_as(:lia, $$insert into public.profiles (display_name) values ('Lia') returning user_id$$);
select public.t_ok(
  (select user_id from public.profiles where display_name = 'Lia') = :lia::uuid,
  'o nome fica na conta de quem salvou');
select public.t_as(:lia, $$with u as (update public.profiles set display_name = 'Lia S.' returning 1) select count(*)::text from u$$);
select public.t_ok(
  (select display_name from public.profiles where user_id = :lia::uuid) = 'Lia S.',
  'a pessoa troca o próprio nome');

-- Teo não lê nem muda o nome da Lia por aqui (o nome dela chega a ele pela
-- casa ou meta que os dois dividem).
select public.t_ok(
  public.t_as(:teo, $$select count(*)::text from public.profiles$$) = '0',
  'outra conta não lê o nome salvo em Ajustes');
select public.t_as(:teo, format($$with u as (update public.profiles set display_name = 'x' where user_id = %L returning 1) select count(*)::text from u$$, :lia));
select public.t_ok(
  (select display_name from public.profiles where user_id = :lia::uuid) = 'Lia S.',
  'outra conta não muda o nome de ninguém');
select public.t_fails(:teo,
  format($$insert into public.profiles (user_id, display_name) values (%L, 'x')$$, :lia),
  'outra conta não salva nome no lugar de ninguém');
select public.t_fails(:lia,
  format($$update public.profiles set display_name = %L$$, repeat('a', 101)),
  'nome muito comprido não entra', '%check%');

-- Teo dá um apelido para a Lia.
select public.t_as(:teo, format($$insert into public.contact_nicknames (id, contact_id, nickname) values ('ab000000-0000-0000-0000-000000000001', %L, 'meu amor') returning id$$, :lia));
select public.t_ok(
  (select user_id from public.contact_nicknames where nickname = 'meu amor') = :teo::uuid,
  'o apelido fica na conta de quem deu');
select public.t_ok(
  public.t_as(:lia, $$select count(*)::text from public.contact_nicknames$$) = '0',
  'quem recebeu o apelido não vê');
select public.t_as(:lia, $$with u as (update public.contact_nicknames set nickname = 'x' returning 1) select count(*)::text from u$$);
select public.t_as(:lia, $$with u as (delete from public.contact_nicknames returning 1) select count(*)::text from u$$);
select public.t_ok(
  (select nickname from public.contact_nicknames where user_id = :teo::uuid) = 'meu amor',
  'outra conta não muda nem apaga o apelido');
select public.t_fails(:lia,
  format($$insert into public.contact_nicknames (id, user_id, contact_id, nickname) values ('ab000000-0000-0000-0000-000000000002', %L, %L, 'x')$$, :teo, :lia),
  'ninguém cria apelido no nome de outra pessoa');
select public.t_fails(:teo,
  format($$insert into public.contact_nicknames (id, contact_id, nickname) values ('ab000000-0000-0000-0000-000000000003', %L, 'outro')$$, :lia),
  'um apelido só por pessoa', '%duplicate%');
select public.t_fails(:teo,
  format($$insert into public.contact_nicknames (id, contact_id, nickname) values ('ab000000-0000-0000-0000-000000000004', %L, 'eu')$$, :teo),
  'não dá apelido para si mesmo', '%check%');

-- Uma edição não troca de quem é o apelido.
select public.t_as(:teo, format($$with u as (update public.contact_nicknames set contact_id = %L, nickname = 'vida' returning 1) select count(*)::text from u$$, :teo));
select public.t_ok(
  (select contact_id from public.contact_nicknames where user_id = :teo::uuid) = :lia::uuid
  and (select nickname from public.contact_nicknames where user_id = :teo::uuid) = 'vida',
  'o apelido muda, mas continua sendo da mesma pessoa');

-- Baixar meus dados leva o nome e os apelidos de cada um.
select public.t_ok(
  (public.t_as(:lia, $$select public.export_my_data()::text$$)::jsonb
     -> 'profiles' -> 0 ->> 'display_name') = 'Lia S.',
  'baixar os dados inclui o próprio nome');
select public.t_ok(
  jsonb_array_length(public.t_as(:lia, $$select public.export_my_data()::text$$)::jsonb
     -> 'contact_nicknames') = 0,
  'os dados da Lia não levam o apelido que o Teo deu');
select public.t_ok(
  (public.t_as(:teo, $$select public.export_my_data()::text$$)::jsonb
     -> 'contact_nicknames' -> 0 ->> 'nickname') = 'vida',
  'baixar os dados inclui os apelidos que a pessoa deu');

-- Quando uma das contas sai, o apelido vai junto.
delete from auth.users where id = :lia::uuid;
select public.t_ok(
  not exists (select 1 from public.contact_nicknames where user_id = :teo::uuid)
  and not exists (select 1 from public.profiles where user_id = :lia::uuid),
  'excluir a conta apaga o nome e os apelidos dados a ela');
delete from auth.users where id = :teo::uuid;

drop function public.t_ok(boolean, text);
drop function public.t_fails(uuid, text, text, text);
drop function public.t_as(uuid, text);
\o
\echo nomes_e_apelidos_test: ok
