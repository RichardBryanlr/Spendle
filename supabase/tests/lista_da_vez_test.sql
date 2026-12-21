-- Testes da migração 0033 (lista da vez e histórico).
-- Rode com supabase/tests/run_tests.sh.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;
\o /dev/null

insert into auth.users (id, email) values
  ('a3300000-0000-0000-0000-000000000001', 'mae@x');

-- Lista como estava antes da 0033: dois itens já lançados num Paguei, um
-- com check ainda não pago e um sem check.
alter table public.shopping_items drop column if exists in_list;
do $$
declare
  u uuid := 'a3300000-0000-0000-0000-000000000001';
  g uuid := 'c3300000-0000-0000-0000-000000000001';
begin
  perform set_config('request.jwt.claim.sub', u::text, true);
  set local role authenticated;
  insert into public.voucher_expenses (id, month, spent_on, category, name, amount_cents)
    values (g, '2026-12', '2026-12-21', 'Mercado', 'Assaí', 1400);
  insert into public.shopping_items (id, month, name, price_cents, checked, launched_expense_id) values
    ('d3300000-0000-0000-0000-000000000001', '2026-12', 'Leite', 500, true, g),
    ('d3300000-0000-0000-0000-000000000002', '2026-12', 'Café', 900, true, g),
    ('d3300000-0000-0000-0000-000000000003', '2026-12', 'Pão', 700, true, null),
    ('d3300000-0000-0000-0000-000000000004', '2026-12', 'Arroz', 2500, false, null);
end $$;

-- Roda duas vezes: a migração pode rodar de novo.
\i supabase/migrations/0033_lista_da_vez.sql
\i supabase/migrations/0033_lista_da_vez.sql
set client_min_messages = warning;

do $$
declare
  u uuid := 'a3300000-0000-0000-0000-000000000001';
  n int;
begin
  perform set_config('request.jwt.claim.sub', u::text, true);
  set local role authenticated;

  -- O que já foi lançado virou compra passada; o resto continua na lista.
  select count(*) into n from public.shopping_items where not in_list;
  if n <> 2 then raise exception 'FALHOU: esperava 2 itens no histórico, achei %', n; end if;
  select count(*) into n from public.shopping_items where in_list;
  if n <> 2 then raise exception 'FALHOU: esperava 2 itens na lista, achei %', n; end if;

  -- Item novo entra na lista.
  insert into public.shopping_items (id, month, name) values
    ('d3300000-0000-0000-0000-000000000005', '2026-12', 'Feijão');
  select count(*) into n from public.shopping_items
   where id = 'd3300000-0000-0000-0000-000000000005' and in_list;
  if n <> 1 then raise exception 'FALHOU: item novo deveria estar na lista'; end if;

  -- Apagar o gasto do Paguei devolve os itens dele para a lista.
  delete from public.voucher_expenses where id = 'c3300000-0000-0000-0000-000000000001';
  select count(*) into n from public.shopping_items
   where in_list and launched_expense_id is null
     and id in ('d3300000-0000-0000-0000-000000000001', 'd3300000-0000-0000-0000-000000000002');
  if n <> 2 then raise exception 'FALHOU: esperava 2 itens de volta na lista, achei %', n; end if;
end $$;

\o
\echo 'lista_da_vez: ok'
