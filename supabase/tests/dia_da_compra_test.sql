-- Testes da migração 0032 (dia em que o item foi pego).
-- Rode com supabase/tests/run_tests.sh.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;
\o /dev/null

insert into auth.users (id, email) values
  ('a3200000-0000-0000-0000-000000000001', 'dia@x');

-- Itens marcados antes da migração: o do mês certo ganha o dia da última
-- alteração; o desmarcado e o alterado em outro mês ficam sem dia.
alter table public.shopping_items drop column if exists bought_on;
insert into public.shopping_items (id, user_id, month, name, checked, updated_at) values
  ('d3200000-0000-0000-0000-000000000001', 'a3200000-0000-0000-0000-000000000001', '2026-12', 'Carne', true, '2026-12-08 15:00-03'),
  ('d3200000-0000-0000-0000-000000000002', 'a3200000-0000-0000-0000-000000000001', '2026-12', 'Arroz', false, '2026-12-08 15:00-03'),
  ('d3200000-0000-0000-0000-000000000003', 'a3200000-0000-0000-0000-000000000001', '2026-11', 'Café', true, '2026-12-02 10:00-03');

\i supabase/migrations/0032_dia_da_compra.sql
-- Roda de novo: a migração pode rodar duas vezes.
\i supabase/migrations/0032_dia_da_compra.sql
set client_min_messages = warning;

do $$
declare
  d date;
  n int;
begin
  select bought_on into d from public.shopping_items
   where id = 'd3200000-0000-0000-0000-000000000001';
  if d is distinct from date '2026-12-08' then
    raise exception 'FALHOU: dia da carne = %', d;
  end if;
  select count(*) into n from public.shopping_items
   where user_id = 'a3200000-0000-0000-0000-000000000001' and bought_on is not null;
  if n <> 1 then raise exception 'FALHOU: % itens com dia', n; end if;

  -- O dono grava e apaga o dia normalmente.
  perform set_config('request.jwt.claim.sub', 'a3200000-0000-0000-0000-000000000001', true);
  set local role authenticated;
  update public.shopping_items set bought_on = '2026-12-15'
   where id = 'd3200000-0000-0000-0000-000000000002';
  select bought_on into d from public.shopping_items
   where id = 'd3200000-0000-0000-0000-000000000002';
  if d is distinct from date '2026-12-15' then
    raise exception 'FALHOU: não gravou o dia: %', d;
  end if;
  reset role;
end $$;

delete from public.shopping_items where user_id = 'a3200000-0000-0000-0000-000000000001';
delete from auth.users where id = 'a3200000-0000-0000-0000-000000000001';

\o
\echo 'dia da compra: ok'
