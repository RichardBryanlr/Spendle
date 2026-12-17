-- Testes da migração 0024 (o salário bruto em Ajustes).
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
  ('db000000-0000-0000-0000-0000000000b3', 'lia-bruto@x'),
  ('dc000000-0000-0000-0000-0000000000c4', 'teo-bruto@x');
\set lia '''db000000-0000-0000-0000-0000000000b3'''
\set teo '''dc000000-0000-0000-0000-0000000000c4'''

-- Lia salva o líquido e o bruto juntos.
select public.t_as(:lia, $$insert into public.user_settings (salary_cents, gross_salary_cents) values (400000, 500000) returning user_id$$);
select public.t_ok(
  (select gross_salary_cents from public.user_settings where user_id = :lia::uuid) = 500000,
  'o bruto fica na conta de quem salvou');

-- Quem já tinha Ajustes salvos antes da 0024 fica com o bruto zerado.
select public.t_as(:teo, $$insert into public.user_settings (salary_cents) values (300000) returning user_id$$);
select public.t_ok(
  (select gross_salary_cents from public.user_settings where user_id = :teo::uuid) = 0,
  'sem bruto informado, fica zero');

-- Teo não lê nem muda o salário da Lia.
select public.t_ok(
  public.t_as(:teo, $$select count(*)::text from public.user_settings$$) = '1',
  'outra conta só vê os próprios Ajustes');
select public.t_as(:teo, format($$with u as (update public.user_settings set gross_salary_cents = 1 where user_id = %L returning 1) select count(*)::text from u$$, :lia));
select public.t_ok(
  (select gross_salary_cents from public.user_settings where user_id = :lia::uuid) = 500000,
  'outra conta não muda o bruto de ninguém');
select public.t_fails(:lia,
  $$update public.user_settings set gross_salary_cents = -1$$,
  'bruto negativo não entra', '%check%');

-- Baixar meus dados leva o bruto.
select public.t_ok(
  (public.t_as(:lia, $$select public.export_my_data()::text$$)::jsonb
     -> 'user_settings' -> 0 ->> 'gross_salary_cents') = '500000',
  'baixar os dados inclui o salário bruto');

delete from auth.users where id in (:lia::uuid, :teo::uuid);

drop function public.t_ok(boolean, text);
drop function public.t_fails(uuid, text, text, text);
drop function public.t_as(uuid, text);
\o
\echo salario_bruto_test: ok
