-- Testes da migração 0036 (a reserva da volta das férias).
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
  ('f1000000-0000-0000-0000-0000000000a1', 'lia-reserva@x'),
  ('f2000000-0000-0000-0000-0000000000a2', 'teo-reserva@x');
\set lia '''f1000000-0000-0000-0000-0000000000a1'''
\set teo '''f2000000-0000-0000-0000-0000000000a2'''

-- Lia lança as férias e cria a meta da volta; Teo tem uma meta só dele.
select public.t_as(:lia, $$insert into public.salary_benefits (id, kind, monthly_cents, start_date, days)
  values ('f1e00000-0000-0000-0000-000000000001', 'vacation', 300000, '2026-12-22', 30) returning id$$);
select public.t_as(:lia, $$select public.create_goal('Volta das férias', 124000, '2026-12', 'Lia')$$) as g \gset
select public.t_as(:teo, $$select public.create_goal('Do Teo', 10000, null, 'Teo')$$) as gteo \gset

-- Lia liga as férias à própria meta.
select public.t_as(:lia, format($$update public.salary_benefits set reserve_goal_id = %L returning id$$, :'g'));
select public.t_ok(
  (select reserve_goal_id from public.salary_benefits where id = 'f1e00000-0000-0000-0000-000000000001') = :'g'::uuid,
  'as férias ficam ligadas à meta');

-- Não liga a uma meta de que não participa.
select public.t_fails(:lia,
  format($$update public.salary_benefits set reserve_goal_id = %L$$, :'gteo'),
  'meta de outra pessoa não entra', '%participa%');
select public.t_fails(:lia,
  format($$insert into public.salary_benefits (id, kind, start_date, reserve_goal_id)
    values ('f1e00000-0000-0000-0000-000000000002', 'vacation', '2027-07-01', %L)$$, :'gteo'),
  'nem em férias novas', '%participa%');

-- Mudar outra coluna continua valendo.
select public.t_as(:lia, $$update public.salary_benefits set days = 20 returning id$$);
select public.t_ok(
  (select days from public.salary_benefits where id = 'f1e00000-0000-0000-0000-000000000001') = 20,
  'editar as férias ligadas salva');

-- Desligar e ligar de novo.
select public.t_as(:lia, $$update public.salary_benefits set reserve_goal_id = null returning id$$);
select public.t_as(:lia, format($$update public.salary_benefits set reserve_goal_id = %L returning id$$, :'g'));

-- Excluir a meta desliga as férias, sem apagar nada delas.
delete from public.goals where id = :'g'::uuid;
select public.t_ok(
  (select reserve_goal_id is null from public.salary_benefits where id = 'f1e00000-0000-0000-0000-000000000001'),
  'meta excluída deixa as férias sem meta');

delete from auth.users where id in (:lia::uuid, :teo::uuid);

drop function public.t_ok(boolean, text);
drop function public.t_fails(uuid, text, text, text);
drop function public.t_as(uuid, text);
\o
\echo reserva_volta_ferias_test: ok
