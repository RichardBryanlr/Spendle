-- Testes da migração 0023 (vales que a empresa paga para as pessoas).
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
  ('e1000000-0000-0000-0000-0000000000b1', 'ana-vales-empresa@x'),
  ('e2000000-0000-0000-0000-0000000000b2', 'beto-vales-empresa@x');
\set ana '''e1000000-0000-0000-0000-0000000000b1'''
\set beto '''e2000000-0000-0000-0000-0000000000b2'''
\set padaria '''e3000000-0000-0000-0000-0000000000b3'''
\set oficina '''e4000000-0000-0000-0000-0000000000b4'''

select public.t_as(:ana, format($$insert into public.companies (id, name) values (%L, 'Padaria') returning id$$, :padaria));
select public.t_as(:beto, format($$insert into public.companies (id, name) values (%L, 'Oficina') returning id$$, :oficina));

-- Ana cadastra o vale-refeição que a padaria paga para duas pessoas.
select public.t_as(:ana, format($$insert into public.company_vouchers (id, company_id, name, pay_day, recipients)
  values ('e5000000-0000-0000-0000-0000000000b5', %L, 'Vale-refeição', 5,
          '[{"id": "r1", "name": "Carla", "amount_cents": 60000},
            {"id": "r2", "name": "Davi", "amount_cents": 45000}]') returning id$$, :padaria));
select public.t_ok(
  (select user_id from public.company_vouchers where name = 'Vale-refeição') = :ana::uuid,
  'o vale da empresa fica na conta de quem cadastrou');
select public.t_ok(
  public.t_as(:ana, $$select jsonb_array_length(recipients)::text from public.company_vouchers$$) = '2',
  'a dona da empresa vê quem recebe o vale');

-- Beto não vê nem muda os vales da padaria.
select public.t_ok(
  public.t_as(:beto, $$select count(*)::text from public.company_vouchers$$) = '0',
  'outra conta não vê os vales de uma empresa que não é dela');
select public.t_as(:beto, $$with u as (update public.company_vouchers set name = 'x' returning 1) select count(*)::text from u$$);
select public.t_ok(
  (select name from public.company_vouchers where id = 'e5000000-0000-0000-0000-0000000000b5') = 'Vale-refeição',
  'outra conta não muda os vales de ninguém');
-- Nem cadastra um vale na empresa de outra pessoa.
select public.t_fails(:beto,
  format($$insert into public.company_vouchers (id, company_id, name) values ('e6000000-0000-0000-0000-0000000000b6', %L, 'x')$$, :padaria),
  'não dá para pôr vale na empresa de outra pessoa', '%row-level security%');
-- E Ana não leva o vale para a empresa do Beto.
select public.t_fails(:ana,
  format($$update public.company_vouchers set company_id = %L$$, :oficina),
  'não dá para mover o vale para a empresa de outra pessoa', '%row-level security%');

-- Formato e tamanho.
select public.t_fails(:ana,
  $$update public.company_vouchers set recipients = '{"name": "x"}'$$,
  'quem recebe precisa ser uma lista', '%check%');
select public.t_fails(:ana,
  format($$update public.company_vouchers set name = %L$$, repeat('a', 101)),
  'nome muito comprido não entra', '%check%');
select public.t_fails(:ana,
  $$update public.company_vouchers set pay_day = 32$$,
  'o dia do vale vai de 1 a 31', '%check%');

-- Marcar o mês como pago.
select public.t_as(:ana, $$with u as (update public.company_vouchers set paid_months = '{2026-12}' returning 1) select count(*)::text from u$$);
select public.t_ok(
  (select paid_months from public.company_vouchers where id = 'e5000000-0000-0000-0000-0000000000b5') = '{2026-12}',
  'a dona marca o mês do vale como pago');

-- Baixar meus dados leva os vales da empresa.
select public.t_ok(
  (public.t_as(:ana, $$select public.export_my_data()::text$$)::jsonb
     -> 'company_vouchers' -> 0 ->> 'name') = 'Vale-refeição',
  'baixar os dados inclui os vales da empresa');
select public.t_ok(
  jsonb_array_length(public.t_as(:beto, $$select public.export_my_data()::text$$)::jsonb
     -> 'company_vouchers') = 0,
  'os dados do Beto não levam os vales da padaria');

-- Os vales pessoais continuam separados.
select public.t_ok(
  public.t_as(:ana, $$select count(*)::text from public.vouchers$$) = '0',
  'os vales da empresa não aparecem nos vales pessoais');

-- Excluir a empresa apaga junto os vales dela.
delete from public.companies where id = :padaria::uuid;
select public.t_ok(
  not exists (select 1 from public.company_vouchers where company_id = :padaria::uuid),
  'excluir a empresa apaga os vales dela');

delete from auth.users where id in (:ana::uuid, :beto::uuid);

drop function public.t_ok(boolean, text);
drop function public.t_fails(uuid, text, text, text);
drop function public.t_as(uuid, text);
\o
\echo vales_da_empresa_test: ok
