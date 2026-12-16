-- Metas em comum sem casa: um casal que não mora junto guarda para uma
-- viagem numa meta conjunta. Cada um vê a meta e o que os dois guardaram
-- nela, mas nunca as despesas, cartões, rendas ou a reserva do outro.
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
  ('e1000000-0000-0000-0000-000000000011', 'lia-meta@x'),
  ('e2000000-0000-0000-0000-000000000022', 'theo-meta@x'),
  ('e3000000-0000-0000-0000-000000000033', 'rui-meta@x');
\set lia '''e1000000-0000-0000-0000-000000000011'''
\set theo '''e2000000-0000-0000-0000-000000000022'''
\set rui '''e3000000-0000-0000-0000-000000000033'''

-- Cada um tem as próprias finanças, sem casa nenhuma.
select public.t_as(:lia, $$insert into public.expenses (id, name, amount_cents, start_month)
  values ('e1e00000-0000-0000-0000-000000000001', 'Terapia', 30000, '2026-12') returning id$$);
select public.t_as(:lia, $$insert into public.one_off_expenses (id, month, name, amount_cents)
  values ('e1e00000-0000-0000-0000-000000000002', '2026-12', 'Farmácia', 8000) returning id$$);
select public.t_as(:lia, $$insert into public.cards (id, name)
  values ('e1e00000-0000-0000-0000-000000000003', 'Cartão da Lia') returning id$$);
select public.t_as(:lia, $$insert into public.extra_incomes (id, month, amount_cents)
  values ('e1e00000-0000-0000-0000-000000000004', '2026-12', 50000) returning id$$);
select public.t_as(:lia, $$insert into public.user_settings (salary_cents) values (700000) returning user_id$$);
select public.t_as(:lia, $$insert into public.emergency_funds (target_cents) values (2000000) returning user_id$$);
select public.t_as(:theo, $$insert into public.expenses (id, name, amount_cents, start_month)
  values ('e2e00000-0000-0000-0000-000000000001', 'Academia', 12000, '2026-12') returning id$$);

-- Lia cria a meta da viagem e o Theo entra com o código.
select public.t_as(:lia, $$select public.create_goal('Viagem', 1500000, null, 'Lia')$$) as g \gset
select invite_code as code from public.goals where id = :'g' \gset
select public.t_ok(
  public.t_as(:theo, format($$select public.join_goal(%L, 'Theo')$$, :'code')) = :'g',
  'Theo entra na meta sem casa');
select public.t_ok(
  public.t_as(:lia, $$select count(*) from public.household_members$$)::int = 0
  and public.t_as(:theo, $$select count(*) from public.household_members$$)::int = 0,
  'ninguém precisou criar ou entrar numa casa');

-- Os dois guardam.
select public.t_as(:lia, format($$insert into public.goal_contributions (goal_id, amount_cents)
  values (%L, 100000) returning id$$, :'g'));
select public.t_as(:theo, format($$insert into public.goal_contributions (goal_id, amount_cents)
  values (%L, 40000) returning id$$, :'g'));

-- Cada um vê a meta, os dois participantes e os dois valores.
select public.t_ok(public.t_as(:theo, $$select count(*) from public.goals$$)::int = 1,
  'Theo vê a meta');
select public.t_ok(public.t_as(:theo, $$select count(*) from public.goal_members$$)::int = 2,
  'Theo vê quem participa');
select public.t_ok(
  public.t_as(:theo, $$select sum(amount_cents) from public.goal_contributions$$)::bigint = 140000,
  'Theo vê o total guardado pelos dois');
select public.t_ok(
  public.t_as(:lia, $$select sum(amount_cents) from public.goal_contributions$$)::bigint = 140000,
  'Lia vê o total guardado pelos dois');

-- Mas nenhum vê as finanças pessoais do outro.
select public.t_ok(public.t_as(:theo, $$select count(*) from public.expenses$$)::int = 1,
  'Theo vê só a própria despesa mensal');
select public.t_ok(public.t_as(:lia, $$select count(*) from public.expenses$$)::int = 1,
  'Lia vê só a própria despesa mensal');
select public.t_ok(public.t_as(:theo, $$select count(*) from public.one_off_expenses$$)::int = 0,
  'Theo não vê os gastos avulsos da Lia');
select public.t_ok(public.t_as(:theo, $$select count(*) from public.cards$$)::int = 0,
  'Theo não vê os cartões da Lia');
select public.t_ok(public.t_as(:theo, $$select count(*) from public.extra_incomes$$)::int = 0,
  'Theo não vê a renda extra da Lia');
select public.t_ok(public.t_as(:theo, $$select count(*) from public.user_settings$$)::int = 0,
  'Theo não vê o salário da Lia');
select public.t_ok(public.t_as(:theo, $$select count(*) from public.emergency_funds$$)::int = 0,
  'Theo não vê a reserva de emergência da Lia');

-- Nem mexe no que é da Lia, na meta ou fora dela.
select public.t_ok(
  public.t_as(:theo, $$with x as (update public.expenses set amount_cents = 0
     where id = 'e1e00000-0000-0000-0000-000000000001' returning 1) select count(*) from x$$)::int = 0,
  'Theo não altera despesa da Lia');
select public.t_ok(
  public.t_as(:theo, format($$with x as (update public.goal_contributions set amount_cents = 1
     where goal_id = %L and user_id = %L returning 1) select count(*) from x$$, :'g', :lia))::int = 0,
  'Theo não altera o valor que a Lia guardou');
select public.t_fails(:theo,
  format($$insert into public.goal_contributions (goal_id, user_id, amount_cents)
    values (%L, %L, 999) $$, :'g', :lia),
  'Theo não guarda em nome da Lia');

-- Quem está fora da meta não vê nada dela.
select public.t_ok(public.t_as(:rui, $$select count(*) from public.goals$$)::int = 0,
  'Rui não vê a meta');
select public.t_ok(public.t_as(:rui, $$select count(*) from public.goal_contributions$$)::int = 0,
  'Rui não vê os valores da meta');

-- Limpa o que outros testes leem sem filtrar por pessoa.
delete from public.emergency_funds where user_id = :lia::uuid;

drop function public.t_ok(boolean, text);
drop function public.t_fails(uuid, text, text, text);
drop function public.t_as(uuid, text);
\o
\echo metas_sem_casa_test: ok
