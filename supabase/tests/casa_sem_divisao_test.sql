-- Testes da migração 0023 (casa sem divisão).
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

-- Pode rodar de novo.
\i supabase/migrations/0023_casa_sem_divisao.sql
set client_min_messages = warning;

insert into auth.users (id, email) values
  ('a3000000-0000-0000-0000-000000000001', 'dono@x');
\set dono '''a3000000-0000-0000-0000-000000000001'''

-- Casa nova começa sem divisão.
select public.t_as(:dono, $$select public.create_household('Casa', 'Dono')$$) as h \gset
select public.t_ok((select split_mode from public.households where id = :'h') = 'none',
                   'casa nova começa sem divisão');

-- Dá para escolher qualquer modo, inclusive voltar para sem divisão.
select public.t_as(:dono, format($$update public.households set split_mode = 'equal' where id = %L returning 1$$, :'h'));
select public.t_ok((select split_mode from public.households where id = :'h') = 'equal', 'muda para partes iguais');
select public.t_as(:dono, format($$update public.households set split_mode = 'none' where id = %L returning 1$$, :'h'));
select public.t_ok((select split_mode from public.households where id = :'h') = 'none', 'volta para sem divisão');

-- Um modo que não existe continua barrado.
do $$
begin
  update public.households set split_mode = 'metade' where name = 'Casa';
  raise exception 'FALHOU (deveria dar erro): modo inválido';
exception when check_violation then null;
end $$;

-- Só sobra uma checagem de split_mode.
select public.t_ok((select count(*) from pg_constraint
                    where conrelid = 'public.households'::regclass and contype = 'c'
                      and pg_get_constraintdef(oid) like '%split_mode%') = 1,
                   'uma checagem só');

drop function public.t_ok(boolean, text);
drop function public.t_as(uuid, text);
\o
\echo casa_sem_divisao_test: ok
