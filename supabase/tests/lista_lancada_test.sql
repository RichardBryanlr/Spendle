-- Testes da migração 0029 (itens da lista que já viraram gasto).
-- Rode com supabase/tests/run_tests.sh.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;
\o /dev/null

-- Roda de novo: a migração pode rodar duas vezes.
\i supabase/migrations/0029_lista_lancada.sql
set client_min_messages = warning;

insert into auth.users (id, email) values
  ('a2900000-0000-0000-0000-000000000001', 'richard@x');

do $$
declare
  u uuid := 'a2900000-0000-0000-0000-000000000001';
  g_vale uuid := 'c2900000-0000-0000-0000-000000000001';
  g_avulso uuid := 'c2900000-0000-0000-0000-000000000002';
  n int;
begin
  perform set_config('request.jwt.claim.sub', u::text, true);
  set local role authenticated;

  insert into public.voucher_expenses (id, month, spent_on, category, name, amount_cents)
    values (g_vale, '2026-12', '2026-12-17', 'Mercado', 'Assaí', 2500);
  insert into public.one_off_expenses (id, month, name, amount_cents)
    values (g_avulso, '2026-12', 'Assaí', 900);
  insert into public.shopping_items (id, month, name, price_cents, checked, launched_expense_id) values
    ('d2900000-0000-0000-0000-000000000001', '2026-12', 'Leite', 500, true, g_vale),
    ('d2900000-0000-0000-0000-000000000002', '2026-12', 'Sabão', 2000, true, g_vale),
    ('d2900000-0000-0000-0000-000000000003', '2026-12', 'Chocolate', 900, true, g_avulso),
    ('d2900000-0000-0000-0000-000000000004', '2026-12', 'Arroz', 2500, false, null);

  -- Apagar o gasto do vale libera os itens dele, e só os dele.
  delete from public.voucher_expenses where id = g_vale;
  select count(*) into n from public.shopping_items where launched_expense_id is not null;
  if n <> 1 then raise exception 'FALHOU: esperava 1 item ainda lançado, achei %', n; end if;

  -- O mesmo para o gasto avulso.
  delete from public.one_off_expenses where id = g_avulso;
  select count(*) into n from public.shopping_items where launched_expense_id is not null;
  if n <> 0 then raise exception 'FALHOU: itens seguem lançados: %', n; end if;

  -- Os itens continuam marcados (foram pegos), só voltam a poder ser lançados.
  select count(*) into n from public.shopping_items where checked;
  if n <> 3 then raise exception 'FALHOU: o check mudou: %', n; end if;
  reset role;
end $$;

-- Ninguém chama a função de limpeza direto.
do $$
begin
  if has_function_privilege('authenticated', 'public.shopping_items_clear_launched()', 'execute') then
    raise exception 'FALHOU: authenticated pode chamar a função de limpeza';
  end if;
end $$;

\o
\echo 'lista lançada: ok'
