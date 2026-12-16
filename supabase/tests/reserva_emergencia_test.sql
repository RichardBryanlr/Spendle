-- Testes da migração 0018 (reserva de emergência).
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
  ('d7000000-0000-0000-0000-000000000071', 'joana-emerg@x'),
  ('d8000000-0000-0000-0000-000000000082', 'kaio-emerg@x');
\set joana '''d7000000-0000-0000-0000-000000000071'''
\set kaio '''d8000000-0000-0000-0000-000000000082'''

-- Joana define a meta e guarda um valor.
select public.t_as(:joana, $$insert into public.emergency_funds (target_cents, saved_cents) values (1380000, 690000) returning user_id$$);
select public.t_ok(
  (select user_id from public.emergency_funds) = :joana::uuid,
  'a linha fica com a conta de quem salvou');

-- Kaio não vê nem muda a reserva da Joana.
select public.t_ok(
  public.t_as(:kaio, $$select count(*)::text from public.emergency_funds$$) = '0',
  'outra conta não vê a reserva');
select public.t_as(:kaio, format($$with u as (update public.emergency_funds set saved_cents = 0 where user_id = %L returning 1) select count(*)::text from u$$, :joana));
select public.t_ok(
  (select saved_cents from public.emergency_funds where user_id = :joana::uuid) = 690000,
  'outra conta não muda a reserva');
select public.t_fails(:kaio,
  format($$insert into public.emergency_funds (user_id, target_cents) values (%L, 1)$$, :joana),
  'outra conta não cria reserva no nome de ninguém');

-- Valor negativo não entra.
select public.t_fails(:joana,
  $$update public.emergency_funds set saved_cents = -1$$,
  'guardado não fica negativo', '%check%');

-- Baixar meus dados leva a reserva.
select public.t_ok(
  (public.t_as(:joana, $$select public.export_my_data()::text$$)::jsonb
     -> 'emergency_funds' -> 0 ->> 'saved_cents')::bigint = 690000,
  'baixar os dados inclui a reserva de emergência');
select public.t_ok(
  jsonb_array_length(public.t_as(:kaio, $$select public.export_my_data()::text$$)::jsonb
     -> 'emergency_funds') = 0,
  'os dados de outra conta não levam a reserva da Joana');

drop function public.t_ok(boolean, text);
drop function public.t_fails(uuid, text, text, text);
drop function public.t_as(uuid, text);
\o
\echo reserva_emergencia_test: ok
